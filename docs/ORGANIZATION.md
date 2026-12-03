# Organization Setup

One-time steps so that each project only runs `composer require` and adds the
label. An owner of the `fourkitchens` GitHub organization does these.

## Secrets

Set each secret once on the organization, not on each repo.

| Name | Value | Needed |
| --- | --- | --- |
| `ANTHROPIC_API_KEY` | Claude Console → Settings → API keys | Yes, or `CLAUDE_CODE_OAUTH_TOKEN` |
| `PRODUCTIVE_API_TOKEN` | Productive → Settings → API integrations. Use a token that can read the projects' tasks. | No. Without it, the bot reviews against the PR description. |

### Add a secret

In GitHub: organization → Settings → Secrets and variables → Actions → New
organization secret. Pick **Selected repositories** and add the repos that use
the review. Or, with the GitHub CLI:

```bash
gh secret set ANTHROPIC_API_KEY --org fourkitchens --visibility selected --repos "site-a,site-b"
gh secret set PRODUCTIVE_API_TOKEN --org fourkitchens --visibility selected --repos "site-a,site-b"
```

Each command asks for the value.

### Give a new repo access

`--repos` replaces the whole list, so add the repo in GitHub instead:
organization → Settings → Secrets and variables → Actions → the secret →
Repository access → add the repo. Or, with the API:

```bash
REPO_ID=$(gh api repos/fourkitchens/<repo> --jq .id)
gh api -X PUT orgs/fourkitchens/actions/secrets/ANTHROPIC_API_KEY/repositories/$REPO_ID
gh api -X PUT orgs/fourkitchens/actions/secrets/PRODUCTIVE_API_TOKEN/repositories/$REPO_ID
```

### How projects use them

The project's `.github/workflows/claude-review.yml` passes each secret by name
to the review. `${{ secrets.NAME }}` reads the repo secret if there is one, and
the organization secret if not. So:

* A repo with access to the organization secrets needs no setup.
* A repo secret with the same name replaces the organization secret for that
  repo only, for example to bill one client's reviews to their own API key.

Notes:

* On the GitHub Free plan, organization secrets work only in public repos.
  Private repos need a paid plan.
* GitHub doesn't give secrets to PRs from forks, so the review doesn't run on them.
* To change a key, set the organization secret again. All repos use the new
  value on their next run.

## Packagist

Publishing on [Packagist](https://packagist.org/) lets projects install with
`composer require` and no `repositories` entry.

1. Sign in to Packagist with a GitHub account that maintains the other
   `fourkitchens/*` packages.
2. Go to <https://packagist.org/packages/submit>, enter
   `https://github.com/fourkitchens/pr-review-kit` and submit.
3. Check that the package page lists the `v1.x.y` releases.
4. On the package page, add the other maintainers.

### Auto-update

Packagist must hear about each new tag, or projects won't see new releases.

If you signed in with GitHub and gave Packagist access to the `fourkitchens`
organization, Packagist adds the webhook itself. The package page then shows no
"not auto-updated" warning.

If the warning shows, add the webhook by hand. In GitHub: pr-review-kit →
Settings → Webhooks → Add webhook:

* **Payload URL:** `https://packagist.org/api/github?username=<packagist user>`
* **Content type:** `application/json`
* **Secret:** your Packagist API token (Packagist → your profile → Show API Token)
* **Events:** just the push event

Push a tag or click **Redeliver** on the webhook to test it. The package page
shows the update time.

### Check it

In any project:

```bash
composer show --all fourkitchens/pr-review-kit
```

It lists the versions without a `repositories` entry.
