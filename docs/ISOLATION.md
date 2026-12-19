# Isolation Recipes

[Write the spec on A](A_SIDE.md) · [Implement on B](B_SIDE.md)

What a model could read while it implemented is the one thing the CI gates cannot see. These recipes
limit which sources it can reach. No tool here records what a session actually read. Engineering workflow.
**Not legal advice.**

## Baseline: no recipe

The tooling vouches for the pull-request-level license and diff gates only. It makes no claim about what
the model read at runtime.

## Recipe 1: two machines (primary recommendation)

Machine A does research and spec writing. Machine B does implementation.

- B has never held a clone, an archive or a package cache of the reference.
- Only `specs/` crosses, as a pull request to the implementation repository, reviewed with
  [the A-side guide](A_SIDE.md).
- Close the channels between the machines:
  - no shared clipboard (universal clipboard, remote desktop, KVM software);
  - no synced home directory, dotfiles or cloud folders between A and B;
  - a different model vendor on B, or at least a separate account;
  - any account-level memory or history turned off on B; if you cannot confirm it is off, use a separate
    account;
  - no shared or external MCP servers on B (code search, web search, filesystem, chat or issue-tracker
    connectors);
  - B's agent has no GitHub access to the reference organisation.

## Recipe 2: one machine, separate OS account

For Windows and for IDE-integrated agents.

- Create a new OS user with an empty home directory. Clone only the implementation repository there.
- Reference material stays under another account, with OS permissions denying the implementer account
  read access. The operating system does the blocking, so it covers every agent, subagent and shell command
  the same way.
- Tool settings for the implementer account (checked against vendor documentation on 2026-12-03):
  - Claude Code: `CLAUDE_CONFIG_DIR` moves settings, session history, plugins and auto memory.
    `CLAUDE_CODE_DISABLE_AUTO_MEMORY=1` (or `"autoMemoryEnabled": false`) turns auto memory off. Keep no
    user-level `CLAUDE.md` beyond the contract.
  - Codex: `CODEX_HOME` moves config, the global `AGENTS.md` and memories. Keep memories off
    (`memories.use_memories = false`).
- A lighter variant, relocated config directories under the same OS account, moves only the settings,
  instruction files and memory named in the list above, as the vendor documentation describes them. It
  was not tested whether that reaches every instruction source or memory store a tool has, and it does not
  stop file reads. It is weaker.

Why an OS account and not tool rules, per the Claude Code documentation: the Bash sandbox is off by
default; native Windows runs commands unsandboxed; where the sandbox is on, its default read scope is "the
entire computer, except certain denied directories". Read deny rules cover the built-in file tools and
recognised file commands, and the documentation says other commands can still read a denied file.

Other tools (Cursor, Copilot and others) have not been checked one by one. The OS account boundary applies
to them regardless.

## Recipe 3: allowlisted container (optional; outline only in v0.1)

- Mount the repository and nothing else. No host home directory.
- Egress only through an allowlist proxy: the package registry and the model API.
- No MCP servers.
- The image cannot be rebuilt from inside the session.
