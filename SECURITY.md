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

- **Its Actions** run in a project's CI with the permissions the project's workflow grants them.
- **Its automation** acts through a GitHub App's installation tokens: the CI watcher reads runs and files issues, and
  the SDK taker commits to a project's `dev`, past the rulesets that ask for a pull request.
- **Its commands and its module** run with the gh and git credentials of whoever runs them, and change repositories,
  their branches, their rulesets and their settings. The automation sync command also keeps the App's sign-in on the
  machine, stores the App's private key as a secret of the automation repository, and registers a scheduled task.
- **Its install command** writes the rules and skills every session on the machine reads.

Some parts run a project's own code by design: an Action runs the version and pack commands its inputs give, and
`sdk-locks` and the SDK taker restore the project, the taker in a job that holds no token. That code is the project's.

Please report a case where a part does more than its documentation says, such as:

- writing to a repository, a branch, a tag, a ruleset, a setting or a package feed it doesn't document writing to;
- a token, a key, a sign-in or another secret reaching a log, an artifact, a commit or a file;
- crafted content, such as a branch or tag name, a commit message, a version or a file in a repository, running a
  command no input gives;
- a project's code reaching a token or a secret;
- the candidate or the release command running any of a project's code, which they never do;
- a ruleset definition, or the rulesets command, leaving a branch or a tag open to a change the documents say is
  refused.

A project's own workflows, the permissions it grants them, the secrets it gives them and the code it runs are the
project's responsibility.

If you're unsure whether an issue is security-related, use one of the private channels above.
