# Build and install Vela on Arch Linux

For prebuilt packages, see the [release installation guide](https://github.com/Vysp3r/Vela/wiki/Installation).

Use an existing x86-64 Hyprland desktop with UWSM and a systemd user session.
Vela requires Hyprland 0.56.2 or newer and Quickshell 0.3.1 or newer. The package
recipe lists the required libraries and desktop tools. Use a current system
with the distribution's repositories enabled.

Clone Vela and run the build commands from the checkout as a regular user.
Install the build tools and the native headers needed to run the source generator.

```bash
sudo pacman -Syu --needed base-devel cargo glib2 libpulse libdisplay-info
package_dir="$(mktemp -d)"
scripts/vela-tools package-source "$package_dir"
cd "$package_dir"
makepkg --syncdeps
```

Review the dependency transaction when prompted. The build produces the core
`vela` archive and four optional integration archives. On an existing desktop,
install the core archive from this fresh build directory.

```bash
sudo pacman -U ./vela-[0-9]*-x86_64.pkg.tar.zst
```

Open **Vela** from the application menu in your Hyprland session. Choose **Open
launcher** to try Vela, or **Start setup** to review optional desktop changes.
Package installation leaves home directories, service startup and the login
manager untouched. An existing checkout link at `~/.config/quickshell/vela`
continues to take precedence and needs a separate [migration](packaging.md#container-builds-and-explicit-host-activation).

See [package selection](packaging.md#core-and-optional-integration-packages) if
you want the SDDM, Hyprlock or Hypridle templates. Build from a newer checkout
revision in a fresh directory to update. Install the core and any selected
integration archives at the same version in one transaction.
