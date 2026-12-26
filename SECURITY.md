# Security policy

## Report a vulnerability

Please report a possible vulnerability privately, through either of these channels:

- Open the repository's **Security** tab and choose **Report a vulnerability**.
- Email [security@alonsoft.net](mailto:security@alonsoft.net).

Include the affected release, or the commit an Action is pinned at; a description of the impact; and the smallest
example that reproduces it, such as a workflow and the inputs it passes. Please leave out tokens, keys and other
private data.

We reply after reviewing the report. A report stays private until a fix is released or we agree on its disclosure
with you. Please don't post a vulnerability's details in a public issue.

## Supported versions

Until `1.0.0`, a fix ships in the next release, and a project takes that release to get it. From `1.0.0` on, a fix
ships in the next monthly release, and is backported to each long-term line still supported, as
[Kinds of release](docs/versions.md#kinds-of-release) sets out.

## Scope

Each part of Dev-Workflows acts with credentials of its own:

- **Its Actions** run in a project's CI with the permissions the project's workflow grants their job.
- **Its automation** signs in as a GitHub App with the App's private key, and acts through the App's installation
  tokens.
  - The CI watcher reads runs, and files issues, comments and the label it files them under.
  - The SDK taker reads the projects' repositories and downloads each one's `dev`. It writes `dev` and its own
    `integration/sdk-*` branches. Its App bypasses the ruleset that asks for a pull request, which covers `dev`,
    `release/*` and `main`.
- **Its commands and its module** run with the gh and git credentials of whoever runs them, and change repositories,
  their branches, their rulesets and their settings. The automation sync command also keeps the App's sign-in on the
  machine, stores the App's private key as a secret of the automation repository, and registers a scheduled task.
- **Its install command** writes the machine rules at the user level, which every session on the machine reads. Given
  a project, it writes that project's rules and skills.

Some parts run a project's own code by design:

- `tip-pack` runs the version and pack commands its inputs give, in a job that holds no token that writes.
  `tip-publish` publishes with the token it's given, in a job of its own that runs none of the project's code and no
  package's npm lifecycle scripts.
- `release-check` runs the version command beside its token, in a PowerShell of its own, without the variable that
  carries the token. That keeps the token out of the command's environment, not out of its reach: the job holds the
  token all the same, and a command that looks for it can find it.
- `comparison-pass` runs the version and pack commands its inputs give beside the token it reads releases with, in the
  same way.
- `sdk-locks` restores the project in the job the project's workflow runs it in.
- The SDK taker restores an owner's projects together, in a job of that owner's own run, which holds no token.

That code is the project's.

Please report a case where a part does more than its documentation says, such as:

- writing to a repository, a branch, a tag, a ruleset, a setting or a package feed it doesn't document writing to;
- a token, a key, a sign-in or another secret reaching a log, an artifact, a commit or a file;
- crafted content, such as a branch or tag name, a commit message, a version or a file in a repository, running a
  command no input gives;
- a project's code reaching a token or a secret beyond what its job holds, such as the App's private key or its tokens;
- the candidate or the release command running any of the commit's code, or a hook the project's clone configures;
- a ruleset definition, or the rulesets command, leaving a branch or a tag open to a change the documents say is
  refused.

A project's own workflows, the permissions it grants them, the secrets it gives them and the code it runs are the
project's responsibility.

If you're unsure whether an issue is security-related, use one of the private channels above.
