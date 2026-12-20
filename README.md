# Bitcoin Knots Docker Setup + Fulcrum (BLAKE2b)

This repository provides a Docker-based setup for running Bitcoin Knots and Fulcrum, with optional Tor hidden service for remote Electrum access, an optional LND (Lightning Fork, BLAKE2b) node, and an optional DATUM Gateway for mining.

**Current Bitcoin Knots Version**: 29.5.1.knots20260508
**Current Fulcrum Version**: 2.1.4-blake 
**Current LND Version**: v0.21.8-beta-blake2b.24
**Current DATUM Gateway Version**: v0.5.0beta
**Source**: URLs pulled from https://bitcoinknots.org/, https://github.com/privkeyio/Fulcrum/releases, https://github.com/paulscode/lightning-fork and https://github.com/CONVOYMining/datum_gateway

## How to use

1. Clone this repository

2. Copy the example environment file and customize it:

```bash
cp .env.example .env
```

Edit `.env` to set your desired paths and configuration. For development, the defaults are fine.

3. Create a `bitcoin.conf` file in the repository root directory. This file will be copied into the container during the build process.

4. Create your data directories (if using default paths):

```bash
mkdir bitcoin-data fulcrum-data
```

Optionally create a `tor-data` directory if you plan to enable Tor, a `lnd-data` directory if you plan to enable LND, and a `datum-config` directory if you plan to mine (see the Tor, LND and Mining sections below).

5. Build and start the containers:

```bash
docker compose up --build
```

5. If you see an error from fulcrum saying it can't find the cookie file, make sure in your bitcoin.conf you're allowing the proper docker subnet IP. You can find this by running:

```bash
# Find the docker network name that these containers are on
docker network ls

# Find the subnet of the docker network
docker network inspect <network name> | grep Subnet

# update the bitcoin.conf file with the subnet
```

## How it works

When you run `docker-compose up --build`, the following happens:

### Bitcoin Knots Security & Authenticity

The Dockerfile implements a robust security verification process to ensure the authenticity of Bitcoin Knots binaries:

1. **Multi-stage build**: Uses a separate builder stage to download and verify binaries before copying to the runtime container
2. **Cryptographic verification**:
   - Downloads Bitcoin Knots binaries, SHA256SUMS, and SHA256SUMS.asc files
   - Imports trusted builder keys from the official Bitcoin Knots guix.sigs repository
   - Verifies the GPG signature on SHA256SUMS using these trusted keys
   - Validates the binary checksum against the signed SHA256SUMS file
3. **Clean runtime**: Only verified binaries are copied to the final runtime container

### Fulcrum Security & Authenticity

Fulcrum is built with the same multi-stage verification approach:

1. Downloads the Fulcrum tarball, shasums.txt, and shasums.txt.asc from the official release
2. Imports the trusted Fulcrum release signer key (Kyle Santiago, fingerprint `A47D99B6DB0D715D40C59A2023AE8A8EA7E24E38`) from a keyserver
3. Verifies the GPG signature on shasums.txt using the pinned key fingerprint
4. Validates the binary checksum against the signed shasums.txt file
5. Copies only the verified `Fulcrum` and `FulcrumAdmin` binaries into a slim `debian:bookworm-slim` runtime

### Container Architecture

- **bitcoind container**: Runs Bitcoin Knots with user/group ID matching your host system to avoid permission issues
- **fulcrum container**: Provides an Electrum server interface to the Bitcoin node, running as the same host user ID so it can read bitcoind's `.cookie` file for RPC authentication
- **lnd container** (optional): Runs the Lightning Fork (BLAKE2b) `lnd` node against bitcoind, running as the same host user ID so it can read bitcoind's `.cookie` file for RPC authentication
- **datum-gateway container** (optional): Runs the CONVOY DATUM Gateway against bitcoind, running as the same host user ID so it can read bitcoind's `.cookie` file for RPC authentication. Miners connect to its Stratum port
- **tor container** (optional): Exposes fulcrum as a Tor hidden service so you can connect from remote wallets like Sparrow via Tor
- Containers communicate over a Docker network, with fulcrum connecting to bitcoind's RPC interface, and tor connecting to fulcrum

## Fulcrum configuration

Fulcrum reads its settings from a config file baked into the image at `/home/fulcrum/.fulcrum/fulcrum.conf` (see `fulcrum/fulcrum.conf`). To override, mount a custom conf file over that path in your compose file.

The default config:
- `datadir = /home/fulcrum/db` (persisted via the `${FULCRUM_DATA_PATH}` volume)
- `bitcoind = bitcoind:8332` (container hostname)
- `rpccookie = /home/bitcoin/.bitcoin/.cookie` (auth via bitcoind's cookie, no secrets in env)
- `tcp = 0.0.0.0:50001` (Electrum TCP, matching the port electrs used)

### Data Storage

**Development/Testing**: By default, data is stored in local directories (`./bitcoin-data`, `./fulcrum-data`, `./tor-data`, and `./lnd-data`)

**Production**: For production deployments, you should use external storage volumes (like dedicated SSDs) mounted to your host system:

1. **Mount your external storage** (e.g., SSD) to your host system:
   ```bash
   # Example: mount external SSD to /mnt/bitcoin-storage
   sudo mount /dev/sdX1 /mnt/bitcoin-storage
   sudo mkdir -p /mnt/bitcoin-storage/bitcoin-data
   sudo mkdir -p /mnt/bitcoin-storage/fulcrum-data
   ```

2. **Update your .env file** to use the mounted paths:
   ```bash
   # Production paths in .env
   BITCOIN_DATA_PATH=/mnt/bitcoin-storage/bitcoin-data
   FULCRUM_DATA_PATH=/mnt/bitcoin-storage/fulcrum-data
   ```

This approach provides better performance, dedicated storage space, and easier backup/migration capabilities. Make sure to set proper ownership and permissions on the mounted directories to match your container user IDs.

## Tor Hidden Service (Remote Access)

The tor container creates a Tor hidden service that exposes fulcrum's Electrum port (50001) as a `.onion` address. This lets you connect to your node remotely from wallets that support Tor (like Sparrow Wallet).

### How it works

1. The tor container builds from `tor/Dockerfile` (Alpine + Tor)
2. `tor/torrc` configures a hidden service mapping port 50001 to `fulcrum:50001`
3. On startup, `tor/entrypoint.sh` waits for Tor to generate the hostname and prints the `.onion` address to the container logs
4. The onion address and its private key persist in `./tor-data/` (the mounted volume), so the address stays the same across restarts

### Enabling Tor (disabled by default)

Tor is **disabled by default** — the tor container only starts when you activate it.

1. **Uncomment the profile line** in your `.env` file:

   ```
   COMPOSE_PROFILES=tor
   ```

   This tells Docker Compose to include the `tor` profile on every `docker compose up`.

2. **Create the Tor data directory** (stores the `.onion` private key so the address is stable):

   ```bash
   mkdir tor-data
   ```

3. **Make sure `TOR_DATA_PATH` is set** — `.env.example` already includes `TOR_DATA_PATH=./tor-data`. If you copied `.env.example` to `.env` before this change, add it manually:

   ```
   TOR_DATA_PATH=./tor-data
   ```

That's it. Next `docker compose up` will build and start the tor container automatically.

To disable it again, just comment out or remove `COMPOSE_PROFILES=tor` from `.env`.

### Getting the onion address

After starting the containers, read it from the tor container logs:

```bash
docker compose logs tor
```

You'll see output like:

```
tor  | Waiting for Tor hidden service to be ready...
tor  | ==========================================
tor  |   Tor Hidden Service: xyzabc123def456.onion
tor  |   Connect with Sparrow Wallet:
tor  |     Server:   xyzabc123def456.onion
tor  |     Port:     50001
tor  |     Protocol: TCP (SSL disabled)
tor  | ==========================================
```

You can also read the hostname file directly from the host:

```bash
cat ./tor-data/hostname
```

### Configuring Sparrow Wallet

1. Open Sparrow → Preferences → Connection
2. Set **Server Type** to "Electrum Server"
3. Set **URL** to your `.onion` address (e.g., `xyzabc123def456.onion:50001`)
4. Make sure Sparrow has Tor enabled in its settings (Tools → Restart in Tor mode, or configure the Tor SOCKS proxy under Preferences → Connection → Use Tor)
5. Click "Test Connection"

### Important notes

- **Privacy**: The `.onion` address is public by design — it's how other nodes reach your service. The private key (in `./tor-data/private_key`) is what keeps it secure. Protect the tor-data directory.
- **Back up `./tor-data/`** — losing the private key means getting a new `.onion` address and reconfiguring all connected wallets.
- **Only fulcrum is exposed** via the hidden service. The bitcoind RPC and P2P ports are not routed through Tor — they remain local.
- **The tor container is disabled by default** via Docker Compose profiles. It only starts if `COMPOSE_PROFILES=tor` is set in your `.env` file. To disable an existing setup, just comment out that line.

## LND (Lightning Fork, BLAKE2b)

The lnd container runs [Lightning Fork](https://github.com/paulscode/lightning-fork), the `lnd` fork for the Bitcoin BLAKE2b chain, against bitcoind. It is **disabled by default** and clearnet only (no Tor).

### Enabling LND

1. **Uncomment the profile line** in `.env`:

   ```
   COMPOSE_PROFILES=lnd
   ```

   Combine with Tor if you want both: `COMPOSE_PROFILES=tor,lnd`.

2. **Create the data directory**:

   ```bash
   mkdir lnd-data
   ```

3. Start it: `docker compose up --build`. Build the image alone with `docker compose build lnd`.

### First run: create the wallet

Open a shell inside the container:

```bash
docker exec -it lnd bash
```

Inside it, run the `lncli` commands as normal: `lncli create` the first time, then `lncli unlock` after every restart (there is no auto-unlock) and `lncli getinfo` to check the node. Run `exit` to leave the shell.

### Configuration

Settings live in `lnd/lnd.conf`, baked into the image at `/home/lnd/lnd.conf` and passed to lnd with `--configfile`. To override, mount a custom file over that path. The default:

- `bitcoin.node=bitcoind`, `bitcoind.rpchost=bitcoind:8332`
- `bitcoind.rpccookie=/home/bitcoin/.bitcoin/.cookie` (auth via bitcoind's cookie, no secrets in env)
- ZMQ: `bitcoind.zmqpubrawblock=tcp://bitcoind:28332`, `bitcoind.zmqpubrawtx=tcp://bitcoind:28333`
- `rpclisten=0.0.0.0:10009`, `restlisten=0.0.0.0:8080`, `listen=0.0.0.0:9735`

Ports: **9735** (P2P), **10009** (gRPC), **8080** (REST). Data is persisted in `${LND_DATA_PATH}` (default `./lnd-data`).

### Bumping the pinned version

Edit `LND_VERSION` at the top of `lnd/Dockerfile` to the newest `-blake2b` tag from https://github.com/paulscode/lightning-fork/tags, then rebuild. The exact fork commit and btcd fork version are recorded in the image at `/etc/lightning-fork-commit` and `/etc/btcd-blake2b-version`.

## Mining (DATUM Gateway)

The `datum-gateway` container runs the [CONVOY DATUM Gateway](https://github.com/CONVOYMining/datum_gateway) against bitcoind. It talks to your node over RPC, builds the block templates itself (BLAKE2b capable) and serves them to your ASICs over Stratum — solo, or forwarded to a DATUM pool. It is **disabled by default**.

### Enabling it

1. **Uncomment the profile line** in `.env`:

   ```
   COMPOSE_PROFILES=mining
   ```

   Combine with the other optional services if you want them: `COMPOSE_PROFILES=tor,lnd,mining`.

2. **Create the config directory and copy the example config** (it is mounted read-only at `/app/config` and is not part of the image):

   ```bash
   mkdir -p datum-config
   cp datum/datum_gateway_config.example.json datum-config/config.json
   ```

   Then edit `datum-config/config.json`:

   - `mining.pool_address` — your own Bitcoin address; blocks you find pay here. If it is not a valid address the gateway refuses to start.
   - `api.admin_password` — password for the dashboard (username `admin`). Left blank the dashboard is read-only and no changes can be made from it.
   - `mining.coinbase_tag_primary` / `coinbase_tag_secondary` — text written into the coinbase of blocks you find (max 88 bytes combined, 60 each).
   - `datum.pool_host` — leave `""` to mine solo. See "Pooled mining on Lazarus" below to point it at a pool.

3. **Add the mining lines to your `bitcoin.conf`** (they are commented out in `bitcoin.conf.example`):

   ```
   blocknotify=datum-notify
   blockmaxweight=736000
   ```

   `blocknotify` is how the gateway learns about new blocks in the same instant your node does. Upstream suggests `blocknotify=killall -USR1 datum_gateway`, but that only works on the same machine and the gateway is a separate container: the small `datum-notify` script shipped in the bitcoind image requests the gateway's `GET /NOTIFY` endpoint instead (bash `/dev/tcp`, no extra packages). If the `mining` profile is off the gateway simply is not there, and the script exits 0 without disturbing bitcoind.

   `blockmaxweight=736000` leaves room in the block for the coinbase the gateway reserves — with a pooled/TIDES coinbase around 56k weight, too little room makes the gateway refuse to publish jobs.

   `bitcoin.conf` is copied into the image at build time, so rebuild after editing it:

   ```bash
   docker compose up -d --build
   ```

4. **Start and check the logs**:

   ```bash
   docker compose logs -f datum-gateway
   ```

   The gateway logs its config summary and Stratum listener. Miners point at `<host>:23334` with any username (e.g. your payout address) and no password.

### Configuration

Settings live in `datum-config/config.json` (path in `.env`: `DATUM_CONFIG_PATH`), mounted read-only over `/app/config`. The example is a solo setup:

- `bitcoind.rpccookiefile = /home/bitcoin/.bitcoin/.cookie`, `rpcurl = http://bitcoind:8332` (cookie auth, no secrets in config)
- `bitcoind.notify_fallback = false` — rely on `blocknotify` instead of polling
- `stratum.listen_addr = 0.0.0.0`, `stratum.listen_port = 23334`; `vardiff_min = 4096` (must be a power of two), `vardiff_target_shares_min = 8`
- `api.listen_addr = 0.0.0.0`, `api.listen_port = 7152` — container-internal; the host publishes it on `127.0.0.1` only
- `api.modify_conf = false` — the dashboard cannot rewrite the config file
- `logger.log_to_console = true` — logs go to `docker compose logs`

Unknown keys are ignored, so a typo means the setting silently does not apply: check the option list in `src/datum_conf.c` of the pinned tag. Missing required options (`bitcoind.rpcurl`, `mining.pool_address`) and wrong value types make the gateway exit with the offending option named.

### Pooled mining on Lazarus

[Lazarus](https://pool.lazarus-xbt.xyz) is a BLAKE2b DATUM pool. Replace the `datum` block in `datum-config/config.json` with:

```json
	"datum": {
		"pool_host": "datum.lazarus-xbt.xyz",
		"pool_port": 28915,
		"pool_pubkey": "",
		"pooled_mining_only": true
	}
```

- `pool_pubkey` may be left empty for auto-fetch; copy the key from https://pool.lazarus-xbt.xyz if you prefer to pin it.
- `pooled_mining_only: true` drops miner connections when the pool is unreachable. With `false` the gateway keeps mining and 100% of any block it finds pays `mining.pool_address`.
- Their reference node uses `blockmaxweight=736000`, the same value as above, because their TIDES coinbase can take ~56k weight.

### Renting hash

- Forward TCP **23334** on your router to the host, and point the rented hash at `<your-ip>:23334`. Restrict inbound connections to the rental provider's IP ranges in the host firewall if you can — the Stratum port accepts anyone who reaches it.
- The dashboard/API is bound to `127.0.0.1:7152` on the host only. Reach it through a tunnel: `ssh -L 7152:127.0.0.1:7152 user@host`, then open http://127.0.0.1:7152/.
- The `/NOTIFY` endpoint lives on that same port and is **unauthenticated** (it only triggers a block-template refresh). Never publish 7152 to the internet.

### Troubleshooting

- **Gateway cannot reach RPC or fails on the cookie file** — same cause as step 5 under "How to use": the `rpcallowip` line in `bitcoin.conf` must cover the Docker subnet (`docker network inspect <network> | grep Subnet`).
- **"Could not generate output script for pool addr"** — `mining.pool_address` is not a valid Bitcoin address.
- **Miners connect but get no work** — `blockmaxweight` is too low for the pool's coinbase, or the gateway is not connected to bitcoind's RPC.
- **Checking the notify path by hand** — `docker exec bitcoind datum-notify` prints nothing on success (exit code 0); the gateway logs the notify. `docker exec -e DATUM_NOTIFY_PORT=7153 bitcoind datum-notify` shows the "not reachable" message on stderr.

### Bumping the pinned version

Edit `DATUM_VERSION` **and** `DATUM_COMMIT` at the top of `datum/Dockerfile` together, then rebuild. The build fails outright if the tag resolves to a different commit than `DATUM_COMMIT`, so a moved tag cannot be picked up silently. The commit the running image was built from is recorded at `/etc/datum-gateway-commit`.

## Tab completion

Both containers ship the official upstream completion scripts.

- `docker exec -it bitcoind bash` completes `bitcoin-cli`, `bitcoind` and `bitcoin-tx` commands and options. `bitcoin-cli` gets its command list from the node, so completion needs bitcoind running.
- `docker exec -it lnd bash` completes `lncli` commands and global flags.

For per-command flags plus descriptions, use fish inside the lnd container:

```bash
docker exec -it lnd fish
lncli getinfo <TAB>
```

## Removing / Tearing down

To stop and remove all containers (data volumes persist):

```bash
docker compose down
```

To stop and remove containers AND the named/created volumes:

```bash
docker compose down -v
```

To fully reset, also remove the local data directories:

```bash
docker compose down -v
rm -rf bitcoin-data fulcrum-data tor-data lnd-data
```