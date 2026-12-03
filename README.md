# pam-webcam

Face authentication for `sudo` using [Howdy](https://github.com/boltgolt/howdy), with the normal password prompt as fallback.

- Scope: **sudo only**. Login, screen unlock and polkit stay password-only.
- Camera: NYK NEMESIS (USB, RGB, no IR).
- Known risk: an RGB camera can be fooled by a photo of your face. Accepted here because the machine is at home.

## How it works

`/etc/pam.d/sudo` gets one line before the usual `system-auth` include:

```
auth		sufficient	pam_howdy.so
auth		include		system-auth
```

`sufficient` means a face match is enough to authenticate. If Howdy fails (no match, timeout after 4s, camera missing, SSH session), PAM continues to `system-auth` and asks for the password as before.

## Install

1. Build `python-dlib` without CUDA. The AUR PKGBUILD has `_build_cuda=1` by default, which pulls in `cuda` and `cudnn` (several GB). This script clones it, sets `_build_cuda=0`, shows you the result and runs `makepkg -si`. Expect dlib to take a while to compile.

   ```sh
   ./build-dlib.sh
   ```

2. Build and install Howdy 3.0.2 from the local PKGBUILD in `pkg/howdy/`:

   ```sh
   cd pkg/howdy && makepkg -si && cd -
   ```

   Why not AUR: `howdy` (2.6.1) relies on `pam_python`, which breaks on current Python. `howdy-git` fails in `prepare()` because upstream moved `meson.build` from the repo root into `howdy/` in Nov 2026 (the AUR package is flagged out of date for it). The local PKGBUILD is the AUR one, pinned to the v3.0.2 release tarball with checksums, pointed at the new `howdy/` subdir, without the `howdy-gtk` GUI and polkit workaround (not needed for sudo only). Once AUR `howdy-git` is fixed, it can replace this.

3. Apply the config overrides (see `setup.sh` for the full list):

   ```sh
   sudo ./setup.sh config
   ```

4. Enroll your face. Run it a few times in different lighting (daylight, lamp at night, with and without glasses), giving each a label:

   ```sh
   sudo howdy add
   ```

5. Check recognition live and tune `certainty` / `dark_threshold` if needed:

   ```sh
   sudo howdy test
   ```

6. Open a root shell in another terminal (`sudo -i`) and keep it open, then enable for sudo:

   ```sh
   sudo ./setup.sh enable
   ```

## Verify

```sh
sudo -k && sudo true    # facing the camera: no password prompt
sudo -k && sudo true    # camera covered: password prompt after ~4s
```

Also check: unplugged camera falls back to password, `ssh localhost` then `sudo true` asks for the password, and screen lock / `pkexec true` are unchanged.

## Managing faces

Face models are stored per user in `/etc/howdy/models/<user>.dat`. All commands act on the user running sudo (`$SUDO_USER`); add `-U <user>` to target someone else.

```sh
sudo howdy list                  # show models: ID, date, label
sudo howdy add "evening lamp"    # add a model (label: max 24 chars, no commas)
sudo howdy remove 2              # remove the model with ID 2 (asks to confirm)
sudo howdy clear                 # remove all your models (asks to confirm)
sudo howdy test                  # live camera view with match scores
```

Tips:
- One model per lighting condition works better than many in the same light. Label by condition (`day desk`, `night monitor only`, `glasses`) so you know which to redo.
- If recognition gets worse (new glasses, haircut, moved the desk lamp), `add` a new model for the new situation, or `clear` and re-enroll from scratch.
- `sudo howdy disable 1` turns face auth off everywhere without touching PAM, `sudo howdy disable 0` turns it back on.

## Tuning

Edit with `sudo howdy config` (or change `OVERRIDES` in `setup.sh` and rerun `sudo ./setup.sh config`).

| Key | Value | Why |
|---|---|---|
| `device_path` | `/dev/v4l/by-id/usb-Generic_NYK_NEMESIS_...-video-index0` | stable path, `/dev/videoN` can renumber |
| `frame_width` / `frame_height` | 640 / 480 | 30 fps mode; 1280x720 is only 7 fps on this camera |
| `timeout` | 4 | seconds before falling back to password |
| `certainty` | 3.5 | lower is stricter; raise slightly if it rejects you often |
| `dark_threshold` | 60 | raise if `howdy test` reports most frames as dark in dim light |
| `abort_if_ssh` | true | remote sudo always uses the password |

## After a system update

Since `howdy` and `python-dlib` are built locally, `pacman -Syu` won't rebuild them when their dependencies change. If face auth breaks, sudo just falls back to the password, so nothing locks you out. Fix it as below.

**Quick health check** (run after any `-Syu` that touched `python`, `opencv`, `pam`, `libinih` or `libevdev`):

```sh
python -c "import dlib, cv2; print('ok', dlib.__version__, cv2.__version__)"
sudo -k && sudo true
```

**Python major upgrade (e.g. 3.14 to 3.15).** `python-dlib` is a compiled extension installed under `/usr/lib/python3.X/site-packages`, so a new Python version can't find it (`ModuleNotFoundError: No module named 'dlib'`). Rebuild it:

```sh
./build-dlib.sh
```

`pacman -Qoq /usr/lib/python3.14/` lists every package still built against the old version.

Note for Python 3.15: Howdy 3.0.2 uses `SourceFileLoader.load_module()` in `rubberstamps/__init__.py`, which 3.15 removed (fixed upstream in commit `abdbf4c`, not yet released). It only matters if `[rubberstamps] enabled = true`, which this setup leaves off.

**Shared library bumps** (`libinih`, `libevdev`, `pam`). `pam_howdy.so` links against them. If `journalctl` shows `PAM unable to dlopen(pam_howdy.so)` or a missing `.so`, rebuild Howdy:

```sh
cd pkg/howdy && makepkg -sif && cd -
```

`-f` forces a rebuild of the same version. `/etc/howdy/config.ini` is marked as a backup file, so pacman keeps your settings (a new upstream default would land as `config.ini.pacnew`). Face models in `/etc/howdy/models/` are not part of the package and are never touched.

**Upgrading Howdy to a new release.** Check https://github.com/boltgolt/howdy/releases, then:

```sh
cd pkg/howdy
sed -i 's/^pkgver=.*/pkgver=3.0.3/; s/^pkgrel=.*/pkgrel=1/' PKGBUILD   # new version
updpkgsums                                                            # from pacman-contrib
makepkg -si && cd -
sudo ./setup.sh status      # confirm the managed keys survived
```

Read the release notes first: if the layout moves again (as `meson.build` did in 3.0.1), `build()` needs adjusting. If AUR `howdy-git` gets fixed, you can switch to it instead (`yay -S howdy-git`, it conflicts with and replaces the local package).

**Unrelated updates rewriting `/etc/pam.d/sudo`.** The `sudo` package marks it as a backup file, so an update writes `sudo.pacnew` instead of overwriting. If you merge a `.pacnew`, run `sudo ./setup.sh status` afterwards and `sudo ./setup.sh enable` if the line is gone.

## Disable / rollback

```sh
sudo ./setup.sh disable
```

If sudo itself is broken, use the root shell from step 6 to remove the `pam_howdy.so` line from `/etc/pam.d/sudo`. Both `setup.sh enable` and `disable` leave a timestamped backup next to the file. To uninstall completely: `sudo pacman -R howdy`.
