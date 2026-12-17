---
title: "Bringing My Password Store to a New Machine with pass and Git"
description: "The steps I always forget: moving my GPG key, cloning my pass store from GitHub, and keeping it in sync."
date: 2026-12-17
tags: ["LINUX", "GPG", "PASS", "GIT"]
readingTime: "5 min read"
---

I use [`pass`](https://www.passwordstore.org/), the standard Unix password manager, and keep the store in a private Git repository. Every time I set up a new machine I end up asking an AI the same questions, so this post is my own answer to them.

`pass` keeps each password as a small file encrypted with GPG, inside `~/.password-store`. That gives me two things to bring to a new machine:

1. **My GPG private key**, which decrypts the files.
2. **The store itself**, which lives in a Git repository on GitHub.

Without the key the repository is useless, and without the repository the key has nothing to open.

## 0. Prerequisites

On NixOS I already declare everything I need in my system configuration:

```nix
programs.gnupg.agent = {
  enable = true;
  enableSSHSupport = true;
};

environment.systemPackages = with pkgs; [
  pass
  gnupg
  git
];
```

On any other distro, install `pass`, `gnupg` and `git` from the package manager.

## 1. Export the GPG key on the old machine

On the machine that already has the key:

```sh
# Find the key ID
gpg --list-secret-keys --keyid-format long

# Export the private key (this also includes the public key)
gpg --export-secret-keys --armor <KEY_ID> > priv_key.asc
```

Move `priv_key.asc` to the new machine over something you trust (a USB stick, `scp`...) and **delete it from everywhere afterwards**. It is your whole vault.

## 2. Import and trust the key on the new machine

```sh
gpg --import ~/priv_key.asc
gpg --list-secret-keys
```

An imported key starts with `unknown` trust, and GPG will nag about it. Since this is my own key, I give it ultimate trust:

```sh
gpg --edit-key <KEY_ID>
gpg> trust
# choose 5 = I trust ultimately, confirm with y
gpg> quit
```

Then remove the exported file:

```sh
shred -u ~/priv_key.asc
```

## 3. Get SSH access to GitHub

The store is a private repo, so I clone it over SSH. On a fresh machine I create a new key and add it to GitHub (Settings → SSH and GPG keys):

```sh
ssh-keygen -t ed25519 -C "<your-email>"
eval "$(ssh-agent -s)"
ssh-add ~/.ssh/id_ed25519
cat ~/.ssh/id_ed25519.pub   # paste this into GitHub

ssh -T git@github.com       # check it works
```

## 4. Clone the store

`pass` expects the store at `~/.password-store`, so clone straight into that path:

```sh
git clone git@github.com:<user>/<password-store-repo>.git ~/.password-store
```

Check that it works:

```sh
pass                 # tree of entries
pass show some/entry # should ask for the GPG passphrase
```

If `pass show` asks for the passphrase and prints the password, the key and the store are working together.

## 5. Daily use: keep it in sync

Since the store is a Git repository, `pass` **commits on its own** every time I run `insert`, `generate`, `edit`, `mv` or `rm`. What it does **not** do is push or pull. For that there is `pass git`, which runs any Git command inside the store:

```sh
pass git pull        # before changing anything, bring the other machines' changes
pass generate Personal/site.com 24
pass git push        # after, share the change
```

The habit that saves me from conflicts: **pull before, push after**.

Some commands I use:

| Command                    | What it does                                                        |
| -------------------------- | ------------------------------------------------------------------- |
| `pass`                     | List all entries                                                    |
| `pass show -c path`        | Copy the password to the clipboard (cleared after 45 s)             |
| `pass insert path`         | Save a password I already have                                      |
| `pass generate path 24`    | Generate a 24 character password                                    |
| `pass generate -n path 24` | Same, without symbols                                               |
| `pass edit path`           | Open the entry in `$EDITOR` (useful for adding a username or notes) |
| `pass rm path`             | Delete an entry                                                     |
| `pass git log`             | History of changes                                                  |

## 6. Optional: readable diffs

My store has a `.gitattributes` with `*.gpg diff=gpg`. That only does something if Git knows how to decrypt, so `pass git log -p` shows text instead of "binary files differ":

```sh
pass git config --local diff.gpg.binary true
pass git config --local diff.gpg.textconv "gpg -d --quiet --yes --compress-algo=none --no-encrypt-to --batch --use-agent"
```

This config is local to each clone, so it needs to be repeated on each machine.

## 7. Starting a store from scratch

For the record, this is how the store gets created the first time:

```sh
pass init <KEY_ID>
pass git init
pass git remote add origin git@github.com:<user>/<password-store-repo>.git
pass git push -u origin main
```

## 8. Don't forget: the key expires

My key has an expiration date. When it gets close, I extend it (for the main key and its subkeys) and export it again:

```sh
gpg --quick-set-expire <FINGERPRINT> 1y
gpg --quick-set-expire <FINGERPRINT> 1y '*'
```

The encrypted files don't need to change, because the key is still the same key with a new date.

## Summary

On a new machine:

1. Export the key on the old machine → `gpg --import` → `trust` 5 → delete the `.asc`.
2. New SSH key → add it to GitHub.
3. `git clone ... ~/.password-store`.
4. `pass git pull` before, `pass git push` after.
