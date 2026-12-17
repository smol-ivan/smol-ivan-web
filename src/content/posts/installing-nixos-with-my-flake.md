---
title: "Installing NixOS with My Own Flake, Step by Step"
description: "From an empty disk to my full setup: partitioning, generating the hardware config, installing from my flake and moving the repo to my home folder."
date: 2026-12-17
tags: ["NIXOS", "LINUX", "NIX", "DOTFILES"]
readingTime: "7 min read"
---

My whole system lives in a Git repository: a NixOS flake with Home Manager, Hyprland, Neovim (through nvf) and the rest of my dotfiles. In theory that means reinstalling is trivial. In practice I reinstall rarely enough that I always forget the order: partition, generate the config, clone the repo, swap the hardware file, install, then move the repo out of `/etc`...

This is the checklist I follow, written down once.

## What the repo expects

A few facts about [my config](https://github.com/smol-ivan/stowfiles/tree/nixosfiles) that explain the steps below:

- It lives on the `nixosfiles` branch of the `stowfiles` repository.
- The flake exposes a single host: `nixosConfigurations.nixos-smol`.
- `home.nix` **hardcodes** the repo path as `~/bone/nixosfiles`. Several dotfiles (`hypr`, `alacritty`, `kanata`, `MangoHud`) are symlinks that point straight there with `mkOutOfStoreSymlink`, so I can edit them without a rebuild. Until the repo is in that folder, those links point to nothing.
- `hardware-configuration.nix` is tracked in the repo, but it belongs to one specific machine. A new machine needs its own.

## 1. Boot the installer and get online

Boot the NixOS ISO (I use the minimal one) and become root:

```sh
sudo -i
```

Ethernet usually works right away. For Wi-Fi:

```sh
nmcli device wifi connect "<SSID>" password "<password>"
ping -c 3 nixos.org
```

## 2. Partition the disk (UEFI + GPT)

First, find the right disk. On my machine NixOS goes on the NVMe drive, and Windows has its own separate disk, so I don't touch that one:

```sh
lsblk
```

My layout is:

| Partition   | Size | Type        | Mount   |
| ----------- | ---- | ----------- | ------- |
| `nvme0n1p1` | 2 GB | FAT32 (ESP) | `/boot` |
| `nvme0n1p2` | 8 GB | swap        | —       |
| `nvme0n1p3` | rest | ext4        | `/`     |

I partition with `cfdisk`, which has a simple menu interface (this **erases the disk**):

```sh
DISK=/dev/nvme0n1
cfdisk $DISK
```

Inside `cfdisk`:

1. If the disk is empty, pick **gpt** as the label type. If it already has partitions, select each one and choose **Delete**.
2. On the free space: **New** → `2G` → **Type** → `EFI System`.
3. On the remaining free space: **New** → `8G` → **Type** → `Linux swap`.
4. On the rest: **New** → press Enter to use all the remaining space. The default type, `Linux filesystem`, is already right.
5. **Write** → type `yes` → **Quit**.

Then check the result:

```sh
lsblk $DISK
```

## 3. Format and mount

Labels make it easy to refer to each partition later:

```sh
mkfs.fat -F 32 -n boot ${DISK}p1
mkswap -L swap ${DISK}p2
mkfs.ext4 -L nixos ${DISK}p3

mount /dev/disk/by-label/nixos /mnt
mkdir -p /mnt/boot
mount -o umask=077 /dev/disk/by-label/boot /mnt/boot
swapon /dev/disk/by-label/swap
```

## 4. Generate the default config

```sh
nixos-generate-config --root /mnt
```

This creates two files in `/mnt/etc/nixos/`. I only care about `hardware-configuration.nix`, which has the UUIDs of the partitions I just made and the kernel modules this hardware needs. `configuration.nix` will be replaced by my flake.

## 5. Clone my config

The installer may not have Git, so I get a shell with it:

```sh
nix-shell -p git
git clone -b nixosfiles https://github.com/smol-ivan/stowfiles.git /mnt/etc/nixos/stowfiles
```

I clone over HTTPS because the repository is public and there are no SSH keys on the machine yet.

## 6. Replace the hardware file

```sh
cp /mnt/etc/nixos/hardware-configuration.nix /mnt/etc/nixos/stowfiles/
cd /mnt/etc/nixos/stowfiles
git diff hardware-configuration.nix
```

The diff should only show the new UUIDs (and maybe modules). Since the file is already tracked by Git, the flake sees the change without a `git add`. A **new** file would need `git add`, because flakes only see tracked files.

### Check the machine-specific bits

Before installing on different hardware, I check `configuration.nix` for things that belong to my current machine:

- **The Limine entry for Windows**, which points to the ESP of the Windows disk by its partition GUID. On another machine, remove it or update the GUID (`blkid` gives it as `PARTUUID`).
- **The kanata device path**, which is tied to my specific USB keyboard.
- **The NVIDIA driver** and its environment variables (in `home.nix`, under `uwsm/env`), if the new machine doesn't have an NVIDIA GPU.

## 7. Install from the flake

```sh
nixos-install --flake /mnt/etc/nixos/stowfiles#nixos-smol
```

This takes a while, since it downloads and builds the whole system. At the end it asks for the **root** password.

My user (`chattini`) is declared in the config without a password, so I set one before rebooting, or I won't be able to log in:

```sh
nixos-enter --root /mnt -c 'passwd chattini'
```

Then:

```sh
reboot
```

## 8. Move the repo to my home folder

After the first login, the system works, but the repo is still in `/etc/nixos/stowfiles`, owned by root, and the dotfile symlinks point to `~/bone/nixosfiles`, which doesn't exist yet. So I move it:

```sh
mkdir -p ~/bone
sudo mv /etc/nixos/stowfiles ~/bone/nixosfiles
sudo chown -R chattini:users ~/bone/nixosfiles
```

The `chown` matters: if the repo stays owned by root, Git refuses to work in it ("dubious ownership"), and editing files in Neovim becomes a pain.

Then rebuild from the new location:

```sh
sudo nixos-rebuild switch --flake ~/bone/nixosfiles#nixos-smol
```

From now on I use the `nrs` alias defined in `zsh.nix`, which runs exactly that command.

> Note to self: it is `nrs`, **not** `sudo nrs`. The alias already includes `sudo`, and `sudo` doesn't expand shell aliases anyway.

If Home Manager finds files it would overwrite (for example an `~/.config/hypr` created on the first boot), it renames them with a `.backup` extension (`backupFileExtension = "backup"` in the flake). Those can be deleted once everything works.

## 9. Push over SSH

The repo was cloned over HTTPS, so pushing would ask for a password. Once I have an SSH key on GitHub (see my post about [setting up pass on a new machine](/posts/pass-with-git-on-a-new-machine)), I keep pulling over HTTPS and push over SSH:

```sh
cd ~/bone/nixosfiles
git remote set-url --push origin git@github.com:smol-ivan/stowfiles.git
```

My wallpapers repo gets cloned on its own on the first `switch` (a Home Manager activation script), with the same HTTPS-pull, SSH-push setup.

## Summary

```sh
# Installer
sudo -i
lsblk                                   # find the disk
cfdisk /dev/nvme0n1                     # gpt: ESP 2G, swap 8G, root rest
mkfs.fat / mkswap / mkfs.ext4           # with labels
mount ... /mnt && mount ... /mnt/boot && swapon ...
nixos-generate-config --root /mnt
nix-shell -p git
git clone -b nixosfiles https://github.com/smol-ivan/stowfiles.git /mnt/etc/nixos/stowfiles
cp /mnt/etc/nixos/hardware-configuration.nix /mnt/etc/nixos/stowfiles/
nixos-install --flake /mnt/etc/nixos/stowfiles#nixos-smol
nixos-enter --root /mnt -c 'passwd chattini'
reboot

# First login
mkdir -p ~/bone
sudo mv /etc/nixos/stowfiles ~/bone/nixosfiles
sudo chown -R chattini:users ~/bone/nixosfiles
nrs
```
