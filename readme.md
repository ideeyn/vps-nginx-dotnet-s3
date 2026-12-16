# Brownfield VPS Hardening & Consolidation: NGINX + .NET + S3

How to setup 3 "fresh / brand new" VPS to host everything for the company, myself. Considering time constraint, team size, budget, security, and maintainability.

> Architecture reference snapshot (not a runnable or maintained template). Focus is on design decisions and sanitized reference patterns.

---

## Context & Constraints

### are the servers really fresh with nothing inside, and you did this from scratch?

Actually, no. These servers are leftover from two overlapping third-party vendor with messes and tons of security holes, with zero topology maps a.k.a no proper documentation. How poor the documentation is? it is to the point that I don't know the `proxy server` was exists, nor the `dev server`. Yes, none in our team know how many servers actually we have in total, initially. Our team was Windows-server GUI based, no one know Linux and so on, and we do have so many third-party different vendor jobs mounted on our core ERP system.

So the starting point is, We know only the `prod server` due to an outdated PDF documentation and the fact that admin consoles are open in public internet (yes it is, I was amazed too). I realize, it has no `NGINX`, so it should live somewhere else, but not in this server. Then I trace our DNS record, and realize it doesn't point to `prod server`, but another strange IP. So, I try to `ssh` into it using same password (yeah another security holes) as for the prod server, and luckily I can go in (surprise, why did you share the same credential for all 3 VPS... amazing). And yes I got the `NGINX` there, and yes now I got the full path to the `prod server`.

I noticed that the `NGINX` declared 3 flows:
- from our domain to the `prod server`. I know this.
- from our domain to a strange IP, which, after I try to `ssh` into it, using the same credential, turned out to be the `dev server` the similar size as `prod server` (I don't know why you need this size just for dev) and already idle for months while still count in our bill every month.
- from unknown domain to another strange IP. I can't `ssh` into the IP either. why it lists an unknown domain at the first place is even more concerning.

### Why don't you contact the previous vendor instead?

We have so many things mounted on our core ERP, done by separate vendors and some are overlapping. This was done in past by them instead of in-house team, due to the less-urgency and cost-review from stakeholders (mvp, but then goes live). Then when things grow and turned out we need integration, company finally hire more in-house workers and assign tasks to integrate things more properly.

Because it was done by multiple different vendors, some traces are lost. and due to tech-consultant company behaviors, some of their employees are already leaving (time-contracts). So even if we managed to contact every vendor in our list, doesn't guarantee they able to provide back all the informations we need.

### Why you said from scratch then?

because this is even messier than doing it in a fresh server. I need to cleanup leftovers, group things, normalize them to a convention so maintenance can finally have a pattern, full setup the security, and detect things that already goes wrong so far. all of this, should be done while keeping the `LIVE` traffic from disruptions.

When you just bought a new VPS, you will do the same. except, new VPS won't ask you to clean leftovers and investigate historical impacts and troubles while babysitting the `LIVE` traffic. So the jobs I did here, in my argument, is arguably worse than a whole brand new VPS.

### What breaks in security?

The proxy server has unknown domain/vhost configured in `NGINX`, proxying to an unknown IP. Later after checking the monthly bill, turned out we never have more than 3 VPS, so this is something should never be in our `NGINX`. We don't know if one of the two overlapping vendors add that by accident or intentionally for their side projects.

All 3 VPS servers share the same credential, also, they still use pure password instead of SSH key for `ROOT` access. After checking the logs, we do have millions of bruteforce log into port 22 for the `ROOT` access in past months --Seems they're bots, the time interval are really tight in each block of log.

Ports are open to public, even the admin consoles are also open to public through HTTP. All you need is a python script and happy data-breach day! The funnier part is, some of `NGINX` mapping was done from the `proxy server` to the `prod server` through public IP over plain HTTP instead of internal network, so anyone could just bypass the `NGINX` and just hit `http://<prod-ip>:<port>` directly (and yes, defeated the whole `NGINX` purpose)

### What needs (re-)setups?

The entire server items are scattered. Some dockers declared here, some are there. Some use localized volume, some use the global volume. Docker declarations also half done by Portainer GUI, half others done by script. Some are tied to github, some to gitlab (which is already dead from a year ago), and some just pasted through CLI (I can trace the leftover zips). Many of containers bound to `0.0.0.0` and exposing many ports on the public IP. Many are already connected to `proxy server`'s `NGINX` (although they are also done through plain HTTP, which means you could just technically skip the `NGINX` if you want) but you can still find some that are just public and ignore the `proxy server` entirely.

What the team need is, a standarized pattern using a specific `version control` service, with a standarized docker and deployment flow, that will allow us to later apply CI-CD integration seamlessly. Every container should have similar pattern, so scaling up or migration in any possible future won't be another pain story.

### Team Constraints

As I mentioned earlier, my team are Windows-Server persons. No one else knows about Linux, `NGINX`, and so on. They also are GUI persons, means a CLI-only Linux server will slow down the adoption. So, one of the requirements is to introduce some lightweight GUI to at least allow more hands to maintain things when needed.

### Time Constraints

Since I am the only one who get delegated here, and the team admit this is hard for them, I got more flexible time. I need to finish this in about 2 month beside all the existing project deadlines.

### Cost Constraints

After we know things and reported them, and discussed about what's in bill, management said that the `dev server` need to be shutdown, due to cost-reallocation plan they have. So I need to cleanup the entire `dev server` that was a bit interlinked with the `prod server` (API/code references still pointing to it, need to make sure they are either unused / delete-able or to accept some restructures). I need to make sure things are not refferenced anymore in the `LIVE` traffic flow, and do shutdown test for a period of time before finally terminate the entire server from our bill. I should now then think how to do future tests without previous `dev server` in budget (I can see, the previous `dev server` budget is too unnecessary. Why you need similar-to-prod server spec just for dev?).

---

## Architecture & Flow

Let's talk about 2 things: the security flow between servers and to outside world, AND file/data managements inside each server (topology and layout are sanitized).

---

First, here what the good-luck connections look like in the past:

```mermaid
flowchart LR
    CLIENT -->|"Direct HTTP (Bypassed NGINX)"| PROD_APPS
    subgraph PROXY_BOX["Proxy VPS (Shared Root Pass :22)"]
        direction LR
        SSH_P_OLD["SSH :22 (Shared Root Pass)"]
        NGINX_UI_OLD["NGINX UI (Public HTTP, root creds)"]
        NGINX_OLD["NGINX (Partial SSL + Mystery Vhost)"]
    end

    subgraph DEV_BOX["Dev VPS (Idle Months, Prod-Sized Bill)"]
        direction LR
        SSH_D_OLD["SSH :22 (Shared Root Pass)"]
        DEV_APPS["Idle Apps / Stale Backups"]
    end

    subgraph PROD_BOX["Prod VPS (0.0.0.0 Public Ports)"]
        direction LR
        PROD_APPS["Apps (Mixed Docker / Zips)"]
        PROD_ADMIN["Portainer + S3 UI (Public HTTP)"]
        SSH_R_OLD["SSH :22 (Shared Root Pass)"]
    end

    BOT ~~~ ROGUE
    BOT -->|"Port 22 Brute-Force"| SSH_D_OLD
    BOT -->|"Public Admin UIs"| PROD_ADMIN
    BOT -->|"Port 22 Brute-Force"| SSH_P_OLD
    BOT -->|"Port 22 Brute-Force"| SSH_R_OLD
    BOT["Bots / Scanners"] -->|"Public Admin UIs"| NGINX_UI_OLD
    
    CLIENT["Users / Public Clients"] -->|"HTTP / Partial SSL"| NGINX_OLD
    ROGUE["Unknown Domain"] -->|"Mystery Vhost"| NGINX_OLD


    NGINX_OLD -->|"Dead Refs (Plain HTTP)"| DEV_APPS
    NGINX_OLD -->|"Unknown Route"| UNKNOWN["Unknown IP (Not Ours)"]
    NGINX_OLD -->|"Plain HTTP over Public IP"| PROD_APPS
```

You can see how mess is that, and how useless the NGINX (and the whole proxy server) are. Now compare it to mine:

```mermaid
flowchart LR
    CLIENT["Mobile / Web Users"] -->|"HTTPS 443 Only"| NGINX
    CLIENT ~~~ PROXY_SSH
    BOT["Bots / Scanners
    (no chance to root :22)"]  ~~~ PROXY_SSH
    UNK["Unknown Domain
    (disconnected from our NGINX)"]  ~~~ PROXY_SSH

    subgraph PROXY_BOX["Proxy VPS (Docker Only: 80/443 + 22 Key-Only)"]
        direction LR
        PROXY_SSH ~~~ NGINX
        NGINX["Docker NGINX (TLS Terminated)"]
        PROXY_SSH["SSH :22 (Key-Only)"] -->|"Local Forward (localhost:PORT)"| NGINX_UI["NGINX UI (Loopback Only)"]
    end

    TEAM["Engineer / Teammate (~/.ssh/config)"] -->|"SSH :22 Key-Only"| PROXY_SSH
    TEAM -->|"SSH :22 Key-Only"| PROD_SSH
    NGINX ~~~ IDLE
    NGINX ~~~ UNK_IP["unknown IP (disconnected)"]
    NGINX -->|"Private VLAN + Allowlist"| API_PROD
    NGINX -->|"Private VLAN + Allowlist"| S3_STORE

    subgraph DEV_BOX["Dev VPS (finally detach-able)"]
        direction LR
        IDLE["Dead Apps and Services"]
    end

    subgraph PROD_BOX["Prod VPS (Zero Public App/Admin Ports; All Docker)"]
        direction LR
        API_PROD --> DB["Relational DB"]
        API_PROD -->|"VLAN / internal"| S3_STORE["Self-Hosted S3 (VLAN / Internal)"]
        API_PROD[".NET API (Prod)"]
        PROD_SSH["SSH :22 (Key-Only)"] -->|"SSH Shell"| OPS["Scripts, Logs, CI-CD"]
        PROD_SSH -->|"Local Forward (localhost:PORT)"| TOOLS["Admin GUIs (Portainer / S3 :9001 / Folder UI)"]
    end
```

Cleaner, right? *(Dead `Dev VPS` terminated. unknown `NGINX` vhost killed. password SSH disabled on both hosts, SSH keys now could have multi-role instead of one single dangerous `root` access.)*

---

Second, here how things are messed up in each server, in the past:

```text
[Proxy VPS] /
├── etc/nginx/sites-enabled/            # manual vhost edits, no Git history
├── root/proxy-ui/                      # UI config + certs mixed in root's home
└── var/lib/docker/volumes/<hash>/      # anonymous volumes, no map to which app owns what

[Prod VPS] /
├── root/app-upload.zip                 # manual CLI paste, no repo at all
├── opt/legacy-api/                     # tied to dead GitLab (offline ~1 yr) + ./data mount
├── opt/another-feature/                # tied to GitHub
├── home/<user>/web-portal/             # tied to GitHub, completely different folder & deploy steps
├── home/<user>/another-feature/        # tied to dead Gitlab
├── home/<user>/another-folder/         # dead backup of old code
└── var/lib/docker/
    ├── volumes/<random_hash>/          # global Docker volumes scattered from Portainer UI stacks
    └── portainer-stacks/               # half defined in Portainer GUI, half via CLI scripts

[Dev VPS] /                             # prod-sized box, completely out of sync with Prod layout
├── srv/old-experiments/                # different root path than Prod, dead refs still in old code
├── tmp/test-builds/                    # abandoned scripts + manual patches
├── opt/unused-redis/                   # idle container left running/on disk
└── root/manual-db-dumps/               # stale snapshots + random anonymous volumes
```

and here how I organized them now (every project lives in one self-contained folder under `our-containers/`):

```text
[Proxy VPS] /our-containers/
├── nginx-proxy/                        # Docker definitions + gitignored volumes/ (certs, configs)
└── admin-tools/                        # Docker definitions + gitignored volumes/ (NGINX UI, folder/index GUIs)

[Prod VPS] /our-containers/
├── <api-prod>/                         # Docker definitions + gitignored volumes/ (secrets, logs)
├── <api-dev>/                          # 1:1 staging copy on isolated port + gitignored volumes/
├── <web-app>/                          # Docker definitions + gitignored volumes/
├── s3-storage/                         # Docker definitions + gitignored volumes/ (S3 object data)
├── db/                                 # Docker definitions + gitignored volumes/ (database files)
├── db-dev/                             # lightweight copy (no backup, no log history. 1:1 structure match)
└── admin-tools/                        # Docker definitions + gitignored volumes/ (Portainer, folder/index GUIs)

[Dev VPS]
(none currently -- terminated to cut cost. But if we scale up later, new nodes use the exact same our-containers/<project>/ pattern, zero surprises)
```

and yes, I know tradeoffs exists (I will talk about this in the last section). But then, at least my structure and pattern is more easy to migrate to any new server when needed. Why I consider this? because we have so many servers from multiple vendors, and we're planning to centralize them to one single server (and potentially with orbital servers that are still in one AZ / building). 

When that happen, here what I need in the new pattern: `copy the folder` (with `.git`, `volumes/`, and `env` files already inside), `paste` in the **new server**, and just `deploy`. and you are fine --ofcourse, make sure the **new server** has *access* to the `version control`. While in the older abstract pattern, foreach project you should trace where it's declared, where the docker lives and where is the volume, and so on, and copy them all to the new server while making sure these separated configs able to read one another. Times teens of projects and pray for your sanity.

this also make my server `cleaner`, in the way that nothing outside the folder are production-related. If later we wanted to cleanup / free spaces, or find something suspicious outside our folder, it's not a guessing game like it was in the older pattern.

---

## Key Patterns

### 1. Server Consolidation (`3 -> 2`) & Port / VLAN Lockdown

- Traced every API and code reference pointing to the dead 3rd server first to make sure none were actually used in `LIVE` traffic, backed up anything still needed, then turned it off for a soak period before finally dropping the prod-sized VM from the bill.
- Since we don't have a separate Dev VM anymore -- and Prod still has plenty of room for our team and traffic -- testing now runs on `localhost` plus a `1:1` separate-port Docker container (with its own `db-dev`) right on Prod.
- Killed the mystery `NGINX` vhost and cleaned out dead leftovers (like unused Redis containers). 
- turned off password + `root` SSH on both Proxy and Prod in favor of per-member SSH keys. Now only `80/443/22` open on Proxy and `22` on Prod, done that by moving `Proxy -> Prod` onto a `Private VLAN` with `source-IP allowlisting`. Containers bind straight to `VLAN_IP` instead of `0.0.0.0` (since Docker `0.0.0.0` bindings bypass normal `UFW` rules), so you can't just hit `http://<prod-ip>:<port>` directly like in past.
- Wrote copy-paste `~/.ssh/config` aliases + port-forwarding definitions and set up lightweight local-only web GUIs (folder viewer + container index) so Windows/GUI-oriented teammates can still open `Portainer`, `S3` console, `NGINX` UI, and logs safely via `localhost:<port>`. And this documentation won't hurt even if it leaks, because well it does nothing if an attacker doesn't have the SSH key anyway.

### 2. Standardized Pull-Based Deploy Pattern

Every containerized project carries the same lightweight deploy contract inside its repo, so deploying an API or web app works the exact same way everywhere:

```bash
# Conceptual deploy flow (see scripts/deploy.sh for a sanitized mock)
git pull origin main
require_file ".env.secrets"           # fail early if server-only secrets are missing
compose_build_new_image               # compile while the old container keeps serving
compose_swap_and_check "/health"      # quick port rebind (~1-5s), then verify health
```

- Building the new image *before* recreating the running container keeps downtime down to just the brief port swap, and failing early on missing gitignored `.env` / secrets stops broken fresh-clone deploys.
- On error, the script surfaces recent container logs right away instead of dying silently.
- Push to `main`, verify on `localhost` / the `1:1` dev container (automated via CI/CD), then SSH in and trigger the prod deploy off-peak. Why the prod is not fully automated by github actions? it's to make sure that every deploy only done by permitted SSH key in server, not related to the Github leveling and access that might differ one to other projects. If someday github got hacked, our prod will never get trouble --it will only if attacker have access to our server (which means that specific project is less our concern then, the entire server is already in danger)

### 3. Self-Contained Volumes (`our-containers/<project>/`) & Private `S3` Routing

- Moved scattered vendor volumes into one self-contained folder per project under `our-containers/<project>/`, keeping Docker definitions and gitignored `volumes/` side-by-side so moving a service to another server is just copying one folder instead of hunting through `/var/lib/docker/volumes/`.
- Locked the inherited `S3` object-storage container down to `VLAN_IP:9000` for the S3 API (allowlisted to Proxy + internal apps) and `127.0.0.1:9001` for the admin console (SSH port-forward only), keeping file uploads out of `.NET` worker threads while `NGINX` serves `/public-media/` as read-only `GET/HEAD` and rejects write verbs at the edge.

---

## Verification

- External port scan shows Prod exposes only port `22` and Proxy exposes only `80/443/22`.
- password attempt rejected on port `22`, only SSH-key will pass.
- Direct public hits to `admin consoles` fail. Should tunnel first then do SSH port-forwarding.
- `prod` container ports bind strictly to `VLAN_IP` and drop packets from anywhere other than Proxy
- No more anonymous domain and unknown IP in our `NGINX`
- zero broken live flows during all the remaps.
- the `dev` flows are mapped `1:1` just like `prod`. do any deployment to `dev` and check, when nothing break, `prod` can then do the pull and deployment and it's guaranteed to act as same as last tested in `dev` --as long the gitignored items are set properly.

---

## Tradeoffs & Known Limits

- Moving `Proxy -> Prod` onto a `Private VLAN` + allowlist trusts the provider's isolated VLAN boundary without app-layer mTLS (but I think still ok, since we don't go cross-provider for now --shall add mTLS once necessary)
- In the deployment flow, I make them to build first, only when the build is okay then we do the swap with the live build. This minimizes the downtime to only `1-5 seconds`. True zero-downtime will need something like `dual-port` and upstream `NGINX` setup, so you deploy to different port everytime (different from the live) and then map the `NGINX` to the new port. I don't do that yet due to team and time constraints.
- Running on one Prod VPS with human-triggered `./deploy.sh` saves hosting cost and avoids webhook blast radius, **but** leaves zero multi-node HA failover and relies on engineer discipline before swapping prod. Again, team and time constraints, this time with also cost constraints.
- Keeping persistent `volumes/` inside `our-containers/<project>/` makes server migration a 1-folder copy, **but** requires strict `.gitignore` rules (never commit secrets or DB binaries) and discipline never to run `git clean -fdx` inside a live project folder -- mitigated by keeping `volumes/` owned by the container UID (so non-root `git` gets `Permission denied`) plus our server already have backup mechanism.

---

## Repository Layout

- [nginx/site.conf](nginx/site.conf) -- Sanitized Proxy `NGINX` config (TLS termination, rate limits, Private VLAN routing, read-only `S3` media).
- [docker/docker-compose.yml](docker/docker-compose.yml) -- Sanitized `.NET` API compose setup (rebuilt on API deploys).
- [docker/docker-compose.s3.yml](docker/docker-compose.s3.yml) -- Standalone VLAN/loopback-locked `S3` compose setup (lives in its own `our-containers/s3-storage/` folder, untouched by API rebuilds).
- [docker/dockerfile](docker/dockerfile) -- Sanitized multi-stage `.NET` build (`sdk` -> `aspnet`).
- [docker/.env.example](docker/.env.example) -- Sanitized environment config template (`VLAN_IP`, ports, branch) for Compose + `deploy.sh`.
- [scripts/deploy.sh](scripts/deploy.sh) -- Conceptual mock of the guarded pull-based deploy script (`.env.secrets` check, build-before-swap, `ERR` log dump, `/health` verify).
- [assets/](assets/) -- Optional sanitized topology diagrams.
