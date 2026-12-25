# Tasks: add-timer-spec

Tags: **[David]** his review or his yes. Nothing is committed, pushed or opened as a PR without a maintainer's yes in
the current turn (`openspec/project.md`, "The hold rule").

## 1. The spec
- [x] 1.1 Write the `timer` delta from the code on `development` (e3e9b1e3). Each requirement names the tests that pin
  it, and a Not pinned line names what no test holds.
- [x] 1.2 List in the proposal where the code and a document disagree, and what is out of scope.
- [x] 1.3 Tick task 2.4 in `add-contributor-agent-setup/tasks.md`, and add the CHANGELOG entry.
- [x] 1.4 Run the gates: `bash .githooks/pre-commit`, the pinned `openspec validate --all --strict --no-interactive`,
  and `ChangelogRuleDocsTests`.

## 2. Review and archive
- [ ] 2.1 [David] Review the format, which the later as-built specs (2.1, 2.2, 2.3, 2.5 and 2.7) will follow.
- [ ] 2.2 [David] His yes for the commit, the push and the PR into `development`.
- [ ] 2.3 After the merge, archive this change in its own PR, writing the spec's Purpose from the proposal's scope.
