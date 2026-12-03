---
name: project-review-rules
description: Writes or updates this project's PR review rules in docs/agents/pr-review/ for the pr-review-kit review bot, from the project's code, tooling, docs and past PR reviews. Use when setting up the review bot, when the user asks to write, fill in, refresh or improve the review rules or checklists, or after the project's stack or standards change.
---

# Project review rules

The pr-review-kit bot reviews PRs with two sets of rules:

- **Shared rules**, kept in pr-review-kit and loaded first on every review:
  evidence, severity, secrets, debug code, escaping, lock files, what to
  report. If `vendor/fourkitchens/pr-review-kit/rules/shared.md` exists, read
  it. Never copy its items into the project's files.
- **Project rules**, in `docs/agents/pr-review/`, owned by the project. This
  skill writes these.

## 1. Learn the project

Read only what exists. Note facts, not opinions.

- `CLAUDE.md`, `AGENTS.md`, `README.md`, and docs they link to.
- Stack and layout: `composer.json`, `package.json`, custom code folders
  (for Drupal: `web/modules/custom/`, `web/themes/custom/`, `config/`).
- Standards and linters: `phpcs.xml*`, `phpstan.neon*`, `.eslintrc*`,
  `eslint.config.*`, `.stylelintrc*`, `.prettierrc*`, `.editorconfig`, and the
  lint and test jobs in CI (`.github/workflows/`, `.circleci/`).
- Existing conventions: module or theme prefixes, config split folders,
  committed build output, test folders.
- `docs/agents/review-pitfalls.md`, if it exists.

## 2. Find repeat review comments (optional)

Skip this on a new project with few merged PRs.

Run `gh pr list --state merged -L 100 --json number`, then for each PR
`gh api repos/{owner}/{repo}/pulls/<n>/comments` and `.../reviews`. Keep issues
reviewers raised on two or more PRs. Write them to
`docs/agents/review-pitfalls.md`: a `# Review pitfalls` title, 5–8
`## N. <Topic>` sections, one bullet per rule, each ending with a PR number like
`(PR #123)`. Don't invent rules the comments don't show.

## 3. Write the rules

Files: `docs/agents/pr-review/README.md` (the review steps and area table) and
one checklist per area, usually `frontend.md`, `backend.md` and `drupal.md`.
If they don't exist yet, start from the templates in
`vendor/fourkitchens/pr-review-kit/templates/pr-review/`.

- **README.md**: replace `<Drupal>` with the stack and `<site>` with the
  preview site name. Make the area table's paths match this repo. Leave `<N>`,
  `<path>` and the placeholders in the summary format: the bot fills them in.
- **Checklists**: keep the generic items that apply, replace every `<...>`,
  add project items from steps 1–2, delete what doesn't apply. Not Drupal?
  Rename or delete `drupal.md` and update its row in the README table.
- Updating existing files: keep items a person wrote unless they are now
  wrong. Add, fix or remove items; don't rewrite the file.

Each item:

- A bold name and one line: `- **Cache metadata.** Entities loaded in preprocess add their cache tags.`
- A yes-or-no question you can answer from the diff.
- Specific to this project: names its modules, themes, folders or tools.
- Not something a linter in CI already fails on, and not a shared rule.
- Linked, not copied, when a longer project doc exists.

6–10 items per checklist. Remove the `<!-- Template ... -->` comment at the
top of each file you finish.

## 4. Hand over

List the files you changed and, for each, the items you added or removed and
why. Say which `<...>` you couldn't fill. A person reviews the rules before
they are committed.
