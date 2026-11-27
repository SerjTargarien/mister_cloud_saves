# MiSTer Cloud Saves

A utility to sync MiSTer FPGA save files with a cloud server.

> **This is a fork** of [bleach86/mister_cloud_saves](https://github.com/bleach86/mister_cloud_saves) with sync fixes. It updates only from this repository.

## What this fork changes

**Client**
- **Case-insensitive matching.** The SD card (exFAT) ignores upper/lower case, the server doesn't. If the server had a save under two spellings (e.g. `ngpc/X.sav` and `NGPC/X.sav` after a core renamed its folder), the client used to download the stale one over the real save on every sync. It now treats them as one file.
- **No silent overwrites.** Before a download replaces a local save with different content, the local file is copied to `/media/fat/cloud_saves/conflicts/<folder>/<core>/<name>.<unix time>`. That folder is not synced.
- **No pointless re-uploads.** Files the sync has just downloaded are no longer uploaded straight back.

**Server**
- **Stale uploads are refused.** An upload older than the stored version gets HTTP 409, and so does one with the same change counter but different content. This stops a second MiSTer that saved before syncing from replacing a newer save. The client downloads the newer version at its next sync and keeps its own copy in `conflicts/`.
- **Path checks.** User IDs must be UUIDs, and core and file names can't contain `/`, `\`, `..` or NUL, so requests can't reach files outside the saves folder.

**Menu script (`cloud_saves.sh`)**
- **"Change Server" keeps your user ID** when the new server knows it, so the same server can move to a new address without losing your saves. A new ID is only created after an explicit yes.
- **`downloader.ini` is edited as plain text.** Only this tool's section is touched; comments and formatting stay intact.
- **Updates come only from this fork, and only when you run Install or Update.** There's no automatic update through update_all, and an entry left by the original installer is removed. There's also no default public server.

**Compatibility:** client and server keep the same API, so old and new versions work together. An old client against a new server just logs a failed upload on a 409 and gets the newer version at its next sync, without keeping a conflict copy. Update both.

## Features

- Sync save files to/from a cloud server
- Support for multiple MiSTer devices syncing to the same server
- Syncs saves, save states and arcade NVRAM files
- Uses inotify and file hashing to detect changes
- Compression to reduce bandwidth usage
- Core agnostic - works with any MiSTer core that uses save files
- Conflict resolution for multiple devices

## Installation

Grab the [`cloud_saves.sh`](https://github.com/SerjTargarien/mister_cloud_saves/blob/main/scripts/cloud_saves.sh) file from the `scripts` directory in this repository and place it in the `Scripts` folder of your MiSTer FPGA's SD card.

Make sure to make a backup of your saves and savestates directories before proceeding!

Boot up your MiSTer. From the MiSTer menu:

1. Press the **back** action (Esc key on a keyboard).
2. Select the **Scripts** option.
3. Choose **Yes** to allow running scripts.
4. Select the `cloud_saves` script to run it.

This will automatically begin the installation and initial sync process.

Enter the full URL of your server when prompted. There is no default server.

Examples:
`https://saves.example.com/<secret>` (behind a reverse proxy, see [Running behind a reverse proxy](#running-behind-a-reverse-proxy))
`http://192.168.1.45:8000` (home network only)

> Your server must be running and reachable from the MiSTer for the sync to work.
>
> The server has **no authentication**: anyone who can reach it can create users and upload files. Don't expose it to the internet directly; put it behind HTTPS and a secret path, or keep it on your home network.

The script will now begin syncing with the server. Once complete, the MiSTer will reboot automatically.

- **Single MiSTer device:** You’re done! The `mister_save_client` will automatically run in the background on boot and sync your saves.
- **Multiple MiSTer devices:** There are a couple of additional steps to complete (see below).

### Multiple MiSTer Devices

During the initial setup on the first MiSTer, an `.ini` file named `cloud_saves.ini` is created in the root of the SD card.  
Copy this file to the root of the SD card on each additional MiSTer device you want to sync with the same cloud server.

Each device will also need the  
[`cloud_saves.sh`](https://github.com/SerjTargarien/mister_cloud_saves/blob/main/scripts/cloud_saves.sh) script placed in the `Scripts` folder.

Once copied, run the **cloud_saves** script from the MiSTer menu on each additional device. The script will detect the existing `cloud_saves.ini` file and automatically use the same server URL and user ID as the first device.

During the initial sync from the second device onward, if a save file already exists on the server but has a different hash than the local file, a conflict will be detected. You will be prompted to choose which version of the file to keep.

You can choose to:

- Keep the **local** version
- Keep the **server** version

If you choose to keep the local version, it will be uploaded to the server and overwrite the existing server file. This updated version will then be synced to all other devices during their next sync.

You will also have the option to apply the same choice to all remaining conflicts.

> ⚠️ **Important:** If you play the same game on multiple MiSTer devices at the same time, one device's progress loses. The server refuses the older upload, and that device's local file is kept in `/media/fat/cloud_saves/conflicts/` when the newer version replaces it. Play a game on one device at a time, and let it return to the menu (which syncs) before switching.

Other things to know with several devices:

- Keep save folder names spelled the same way (upper/lower case) on every device. The client copes with case differences, but the server stores each spelling separately.
- Deleting a save on one device doesn't delete it on the server; the next sync downloads it again.

## Usage

After the initial setup, the `mister_save_client` will automatically run in the background on MiSTer at boot and sync your save files with the cloud server.

## Updating

This fork is **not** updated by `update` or `update_all`. To update, run the `cloud_saves` script from the MiSTer menu and choose the update option. It updates itself and the launcher from this repository's `main` branch. If this repository's latest release has a newer client, it installs that and runs a sync.

Releases are built by GitHub Actions when a `vX.Y.Z` tag is pushed.

## Uninstallation

To uninstall the `mister_save_client`, run the `cloud_saves` script from the MiSTer menu and choose the uninstall option. This will remove the client and all associated files from your MiSTer SD card.

# Running Your Own Server

## Precompiled Binaries

Precompiled binaries for the server can be found in the [Releases](https://github.com/SerjTargarien/mister_cloud_saves/releases) section of this repository.

## Docker

You can run the server using Docker. A Docker image is available on GitHub Container Registry.

To run the server using Docker, use the following command:

```bash
docker run -d --name mister-saves-container \
           -p 8000:8000 \
           -v mister_saves:/app/user_saves \
           -v mister_sled:/app/user_saves_sled \
           ghcr.io/serjtargarien/mister-cloud-saves:latest
```

The image is published by this repository's GitHub Actions when a `vX.Y.Z` tag is pushed. Until the first release exists, build it yourself (`docker build -t mister-cloud-saves .`). Pin a version tag rather than `latest` if you want updates to happen only when you choose.

This command will:

- Map port `8000` on the host to port `8000` in the container
- Create and mount a Docker volume named `mister_saves` to persist user save files
- Create and mount a Docker volume named `mister_sled` to persist the Sled database

To specify a different port, change the `-p` option. For example, to use port `8080` on the host:

```bash
-p 8080:8000
```

To specify custom directories on the host for saves and the Sled database, replace the `-v` options with paths to your desired directories. For example:

```bash
-v /path/to/your/saves:/app/user_saves \
-v /path/to/your/sled_db:/app/user_saves_sled \
```

To stop and remove the container, use the following commands:

```bash
docker stop mister-saves-container
docker rm mister-saves-container
```

To stay updated with the latest image, you can pull the latest version from GitHub Container Registry:

```bash
docker pull ghcr.io/serjtargarien/mister-cloud-saves:latest
```

Or automate the update process using a tool like [Watchtower](https://containrrr.dev/watchtower/).

```bash
docker run -d \
  --name watchtower \
  -v /var/run/docker.sock:/var/run/docker.sock \
  containrrr/watchtower \
  --cleanup \
  mister-saves-container
```

## Running behind a reverse proxy

The server has no authentication, so don't publish its port to the internet. A setup that works well:

1. Bind the port to a local address only, e.g. `-p 127.0.0.1:8000:8000`.
2. Serve it over HTTPS through a reverse proxy, and forward only requests under a long random path. Example for Caddy:

   ```
   saves.example.com {
       request_body {
           max_size 30MB
       }
       handle_path /<long-random-secret>/* {
           reverse_proxy 127.0.0.1:8000
       }
       handle {
           respond 404
       }
   }
   ```

3. Use `https://saves.example.com/<long-random-secret>` (no trailing `/`) as the server URL on every MiSTer.

HTTPS works on the MiSTer: the client trusts the certificate bundle in `/etc/ssl/cert.pem`. The MiSTer's own `curl` needs `--cacert /etc/ssl/cert.pem` for testing by hand.

## Compiling the Server

This project requires Rust and Cargo to build. You can find installation instructions for Rust [here](https://www.rust-lang.org/tools/install).
This project also requires C toolchain for building some dependencies. Make sure you have a C compiler installed (e.g., `gcc` or `clang`).

```bash
sudo apt install build-essential pkg-config libssl-dev perl make libipc-run-perl # For Debian/Ubuntu
sudo dnf install @development-tools pkgconfig openssl-devel perl-core perl-ExtUtils-MakeMaker perl-IPC-Cmd # For Fedora
```

1. Clone the repository:

   ```bash
   git clone https://github.com/SerjTargarien/mister_cloud_saves.git
   cd mister_cloud_saves
   ```

2. Build the server:

   ```bash
   cargo build --release --bin=mister_save_server --features=server
   ```

3. Run the server:

   ```bash
    ./target/release/mister_save_server
   ```

   or

   ```bash
    cargo run --release --bin=mister_save_server --features=server
   ```

## Compiling the Client

This project requires Rust and Cargo to build. You can find installation instructions for Rust [here](https://www.rust-lang.org/tools/install).

The client is intended to run on the MiSTer FPGA platform, which uses an ARMv7 architecture. To compile the client for MiSTer, you will need to set up a cross-compilation environment.

It is recommended to use the `cross` tool for cross-compiling Rust projects. You can find installation instructions for `cross` [here](https://github.com/cross-rs/cross).

1. Clone the repository:

   ```bash
   git clone https://github.com/SerjTargarien/mister_cloud_saves.git
   cd mister_cloud_saves
   ```

2. Build the client for ARMv7 architecture:

   ```bash
   cross build --target=armv7-unknown-linux-gnueabihf --release --bin=mister_save_client
   ```

3. The compiled binary will be located at:

   ```bash
   ./target/armv7-unknown-linux-gnueabihf/release/mister_save_client
   ```

## License

This project is licensed under the GPLv3 License. See the [LICENSE](LICENSE) file for details.
