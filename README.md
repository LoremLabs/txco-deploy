# txco-deploy

Deploy a [Thanks, Computer](https://www.thanks.computer) workspace from GitHub
Actions.

The action installs a pinned `txco`, lints the workspace, checks each Web ABI
build on a throwaway chassis, runs `txco apply`, and then fetches the site to
see it answer. It wraps the CLI and adds nothing to it: what it does is what
`txco apply` does from a laptop.

Your own steps come first: check out the repository and build the site. The
action does not install Node or run your build.

```yaml
name: deploy
on:
  push:
    branches: [main]

permissions:
  contents: read

# One deploy at a time, and of those waiting only the newest.
concurrency:
  group: deploy-${{ github.ref }}

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v5
      - uses: pnpm/action-setup@v4
      - uses: actions/setup-node@v5
        with:
          node-version-file: www/package.json
          cache: pnpm
          cache-dependency-path: www/pnpm-lock.yaml
      - run: pnpm install --frozen-lockfile && pnpm build
        working-directory: www

      - uses: LoremLabs/txco-deploy@v0
        with:
          tenant: my-tenant
          target: cloud
          web-check: www
          url: https://www.example.com/
          url-file: www/txco-web/public/index.html
          key: ${{ secrets.TXCO_CI_KEY }}
          meta: ${{ secrets.TXCO_CI_META }}
```

## The key

The action signs as a CI actor: a member of the tenant that holds
`opstack:*:read`, `opstack:*:update` and `opstack:*:activate`. Each of the
three is needed, and together they are the least a deploy can have. They do not
reach the tenant's secrets, hostnames or KV. They do reach its traces.

An operator makes the actor:

```sh
txco auth invite --tenant my-tenant --label "ci: my-repo" \
  --caps "opstack:*:read,opstack:*:update,opstack:*:activate"
TXCO_HOME=/tmp/ci-key txco auth accept --token <token> --new-key --name ci \
  --url https://admin.thanks.computer
```

Then two secrets in the repository: `TXCO_CI_KEY` is the file
`/tmp/ci-key/keys/ci.ed25519`, and `TXCO_CI_META` is the `.meta.json` beside
it. Delete the local copies afterwards.

The key does not expire. Revoke the actor (`txco auth revoke-actor`) when the
repository stops deploying.

## What a failure leaves

| What failed | What is live afterwards |
|---|---|
| Your build, the lint, or the web check | The version that was live. Nothing was sent |
| The upload or the validation | The version that was live. A draft is left on the chassis |
| The activation was refused: the chassis's active version moved while this ran | Whatever the other deploy activated. Run the newest commit's workflow again |
| The site did not answer with the new build afterwards | The new version is active on the chassis. The step fails so that somebody looks |

## When a deploy is live

`txco apply` returns when the chassis has activated the new version. The nodes
that serve the site pick it up some seconds later, and until then they answer
with the old one. So give the action `url` and `url-file`: it fetches the
address until it gets exactly that file of this build, three times in a row.

Without `url-file` any answer counts, and that only shows the site is up.

## What deploy order is and is not promised

The `concurrency` group above lets one deploy of a branch run at a time, and
keeps only the newest of those waiting. With it, an older commit does not
replace a newer one.

It does not cover everything:

- A workflow without the group has only `txco apply`'s own check, which refuses
  when another deploy lands while it is running, and not before it starts.
- A deploy from a laptop, a rollback, or an edit in the admin are not ordered
  against a workflow run at all. The last to activate wins.
- A run refused for this reason is not retried. Run it again.

## Inputs

| Input | Default | |
|---|---|---|
| `tenant` | | The tenant to deploy to |
| `key`, `meta` | | The CI actor's key and its `.meta.json`, from secrets |
| `target` | | A target name from `txco.yaml`. Empty uses `chassis` |
| `chassis` | `https://admin.thanks.computer` | The chassis admin URL |
| `working-directory` | `.` | Where `txco.yaml` is |
| `web-check` | | Web ABI builds to check, space-separated |
| `lint` | `true` | Run `txco lint` first |
| `url` | | An address to fetch after the deploy |
| `url-file` | | A file of this build that `url` serves. The step waits until the site answers with exactly this file |
| `txco-version` | `0.2.87` | The release to install |
| `txco-sha256` | | Pin the release archive to a SHA-256 |

## Outputs

`result` (what `txco apply --json` printed, as an array), `deployed`,
`unchanged` and `refused` (stack names, space-separated), and `url` (the
address that was checked).

## The deploy workflow, with no stored secret

`.github/workflows/deploy.yml` is a workflow for other repositories to call.
It deploys a Web ABI build through the console at `console.thanks.computer`,
and the calling repository holds no key:

```yaml
name: Deploy to Thanks, Computer
on:
  push:
    branches: [main]
permissions:
  contents: read
  id-token: write
jobs:
  deploy:
    uses: LoremLabs/txco-deploy/.github/workflows/deploy.yml@v1
```

It has three jobs. `announce` and `deploy` can ask GitHub for a token that
says which repository, branch and workflow they are, and they run none of the
project's code. `build` runs the project's code and can ask for nothing. The
deploy key is made in `deploy`, after the build.

The console admits a job only when this file was read at a commit it lists.
So a change to the file is released by tagging it, adding its commit to
`OPS/console/_lib/releases.mjs` in `LoremLabs/txco-console`, and pushing the
console. The file fetches no other code of ours and names each action it uses
by its commit.

Inputs, all optional: `working-directory`, `build`, `output` (`txco-web`),
`node-version`.

### What the project needs

A build script that writes a [Web ABI](https://www.thanks.computer/docs/advanced/web-abi)
directory, `txco-web/` by default. One package per framework writes it:

| Framework | Package | The build script |
|---|---|---|
| SvelteKit | `@txco/svelte-adapter-thankscomputer` | `vite build` |
| Astro 5 to 7 | `@txco/astro` | `astro build` |
| Nuxt 4, Analog 2, SolidStart (Nitro 2) | `@txco/nitro-preset` | `nuxt generate`, not `nuxt build` |
| React Router 7 and 8, framework mode | `@txco/react-router` | `react-router build`, with `ssr: false` |
| Plain Vite 6 to 8 (React, Vue, Solid, Preact, vanilla) | `@txco/vite-plugin` | `vite build` |

Each package's README says how to set it up. The pages are built as files:
no chassis runs a framework's own server, and the `build` job refuses a build
that has a server entry. What the server did is written as operations (below).

### A backend

A repository with an `OPS/` directory is an ordinary workspace. Its stacks are
deployed with the site, and the build is laid over `OPS/web/`, as `txco apply`
does it anywhere: an endpoint, a form's POST or a redirect is an operation
there.

A nano-op, a `.js` or `.ts` file beside an operation that says
`EXEC "op://name"`, is compiled in the `build` job and travels as wasm. The
`deploy` job compiles nothing, because it holds the key: it keeps only the
build and `OPS/` from what the build handed over, and drops every nano-op's
source before `txco` reads the tree.

`OPS/_sys` and `OPS/_attach`, which `txco dev` writes on your machine, are not
deployed. A `txco.yaml` in the repository is for your machine too: the deploy
writes its own.
