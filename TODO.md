# HeartStakes Roadmap & Implementation Plan

This document outlines the plan to expand **HeartStakes** from a single-version datapack into a multi-version release pipeline with a GitHub Pages landing page and a standalone Rust Windows installer.

---

## Architecture Overview

```text
sowbyspencer/HeartStakes (main branch)
├── HeartStakes/                  # Core datapack source
├── versions/                     # Version-specific pack.mcmeta & syntax overrides
├── installer/                    # Rust GUI installer (HeartStakes-Installer.exe)
├── docs/                         # GitHub Pages static landing page & version selector
├── tests/heartstakes-testpack/   # PackTest integration suite
└── .github/workflows/            # Multi-version CI, packaging, installer build & release
```

---

## Phase 1: Multi-Version Support (Single `main` Branch)

Keep all Minecraft versions in one repository using a shared base datapack and lightweight version overrides rather than separate branches.

- [ ] **Audit Minecraft version compatibility & `pack_format` mapping**
  - Define target Minecraft versions (e.g., `1.21.0–1.21.1` [format `48`], `1.21.2–1.21.3` [format `57`], `1.21.4` [format `61`], `1.21.5` [format `71`], `1.21.6` [format `80`], `1.21.7–1.21.8` [format `81`], and newer releases).
  - Identify any command syntax or NBT differences across versions (e.g., `title` JSON text component format changes in `1.21.5+`, macro storage behavior, or attribute syntax).
- [ ] **Create a version configuration & build script (`scripts/build-release.py` or `.sh`/`.ps1`)**
  - Create a single source-of-truth `versions.json` mapping each target label (e.g., `mc1.21.7-1.21.8`) to its `pack_format`, supported version list, and optional override directory (`versions/<target>/`).
  - Have the build script copy `HeartStakes/`, inject the target `pack_format` into `pack.mcmeta`, layer any version-specific file overrides, and output `HeartStakes-<target>.zip`.
  - Generate a machine-readable `manifest.json` alongside the ZIPs mapping each Minecraft version string (e.g., `"1.21.8"`) to its exact ZIP filename and SHA-256 checksum.
- [ ] **Expand `.github/workflows/validate.yml` and `integration.yml`**
  - Update `validate.yml` to build and statically validate every target defined in `versions.json`.
  - Expand the PackTest matrix in `integration.yml` to run the integration suite against representative Minecraft versions for each supported `pack_format`.

---

## Phase 2: GitHub Releases Pipeline (`package.yml` & `release.yml`)

Use GitHub Releases as the single source of truth for downloadable ZIPs, release notes, and version metadata.

- [ ] **Update `.github/workflows/package.yml`**
  - Run the multi-version build script to produce all `HeartStakes-mc*.zip` archives and `manifest.json`.
  - Validate every generated ZIP (verify `HeartStakes/pack.mcmeta` exists, check `pack_format`, ensure no test files or deprecated folders are bundled).
- [ ] **Update `.github/workflows/release.yml`**
  - Attach all `HeartStakes-mc*.zip` files, `manifest.json`, and `HeartStakes-Installer.exe` to the GitHub Release on tag push (`v*`).
  - Auto-generate a clean compatibility table in the GitHub Release notes listing each Minecraft version and its corresponding ZIP file.
- [ ] **Update root `README.md`**
  - Replace hardcoded `1.21.7` / `1.21.8` references with a link to the GitHub Pages selector and a summary table of supported versions.

---

## Phase 3: GitHub Pages Landing Page (`docs/`)

Provide a clean, user-friendly website for players on Windows, macOS, Linux, and server admins.

- [ ] **Enable GitHub Pages**
  - Configure repository settings to serve GitHub Pages from the `main` branch `/docs` directory (or via a dedicated `pages.yml` workflow).
- [ ] **Build `docs/index.html`, `docs/style.css`, and `docs/app.js`**
  - **Hero Section:** Brief overview of HeartStakes mechanics (`-0.5` hearts on death, `0.5`-heart floor, `+1` heart per Enchanted Golden Apple) and a primary **"Download Windows Installer (.exe)"** button.
  - **Dynamic Version Selector:** Fetch `https://github.com` (and `manifest.json`) on page load so the dropdown automatically stays up to date with every new release.
  - **Manual Installation Guide:** Clear step-by-step instructions for singleplayer worlds, multiplayer servers (`/reload`), and Windows SmartScreen ("More info → Run anyway") guidance for the unsigned `.exe`.
  - **Fallback Behavior:** If the GitHub API rate-limits a visitor, gracefully link directly to `https://github.com`.

---

## Phase 4: Standalone Rust Windows Installer (`installer/`)

Build a lightweight, zero-dependency Windows `.exe` that detects local Minecraft worlds, matches their exact game version, and installs or updates HeartStakes in one click.

- [ ] **Scaffold the Rust project (`installer/Cargo.toml`)**
  - **`eframe` / `egui`**: Native immediate-mode GUI with no WebView2 or external runtime dependencies.
  - **`reqwest` (blocking) + `serde` / `serde_json`**: Fetch latest release metadata, `manifest.json`, and download the matching ZIP.
  - **`fastnbt` + `flate2`**: Parse gzipped `level.dat` files to read each world's exact Minecraft version (`Data.Version.Name`) and existing datapack status.
  - **`rfd`**: Native Windows folder picker for custom launcher paths (Prism, Modrinth, CurseForge) or local server directories.
- [ ] **Implement core installer features (`installer/src/`)**
  - **World Discovery:** Automatically scan `%APPDATA%\.minecraft\saves` and display each world's name, detected Minecraft version, and whether HeartStakes is already installed (plus its current installed version if tracked).
  - **Custom Folder Support:** Allow browsing to any external world folder and manually selecting a Minecraft version if `level.dat` is missing or unrecognized.
  - **Safe Install & Upgrade:** Remove any outdated `HeartStakes*.zip` or extracted `HeartStakes/` directory in `<world>/datapacks/` before writing the new `HeartStakes.zip` to prevent duplicate pack conflicts.
  - **Post-Install Guidance:** Confirm installation and remind the player to run `/reload` if the world is currently open.
- [ ] **Automate `.exe` builds in GitHub Actions**
  - Add a `build-installer` job in `.github/workflows/release.yml` (and PR checks) that compiles `HeartStakes-Installer.exe` (`x86_64-pc-windows-msvc` on `windows-latest` or cross-compiled via `x86_64-pc-windows-gnu`).
  - Upload `HeartStakes-Installer.exe` as a release asset alongside `manifest.json` and the datapack ZIPs.
