# Ternlo Packages

A workspace for independently versioned Ternlo libraries. A command-line tool
should be able to validate input without pulling in an HTTP server. A service
should be able to use scoped queries without installing an identity provider.

**Development preview.** No package has been released. Run the
[offline validation example](CONTRIBUTING.md#run-the-validation-example)
to check a page number and multilingual text with no service grants. The
[CLI](src/main.ternlo) depends only on [validation](packages/validation/ternlo.json).
Read the [design](docs/DESIGN.md), [security boundaries](SECURITY.md),
[project policy](PROJECT.md) and [contribution checks](CONTRIBUTING.md).

For browser-free session development, use the
[trusted session adapter](packages/sessions/README.md) and its
[paired checks](examples/sessions/README.md). The separate
[local OIDC evaluation](examples/oidc/README.md) requires approval for
its dependencies and temporary synthetic provider.

## Delivery outcomes

- [P1 · Workspace and validation](https://github.com/gonz0w/Ternlo-Packages/milestone/1) — One standalone library builds, tests and resolves from a clean consumer with no Web dependency.
- [P2 · Data access](https://github.com/gonz0w/Ternlo-Packages/milestone/2) — Scoped PostgreSQL queries and migrations work in an isolated consumer with bounded recovery.
- [P3 · Identity and access](https://github.com/gonz0w/Ternlo-Packages/milestone/3) — A non-browser consumer demonstrates revocable sessions, identity and resource authorization.
- [P4 · Application services](https://github.com/gonz0w/Ternlo-Packages/milestone/4) — Quotas, audit, jobs, mail and independent account review have reproducible acceptance evidence.
- [P5 · Consumption and maintenance](https://github.com/gonz0w/Ternlo-Packages/milestone/5) — Two independent consumers demonstrate version upgrades, recovery and reviewed release inputs.

[GitHub Issues](https://github.com/gonz0w/Ternlo-Packages/issues) tracks active
work and dependencies. [Ternlo Web](https://github.com/gonz0w/Ternlo-Web) owns
browser integration. This workspace must be usable independently of Web and any
reference application. Follow [capability review](docs/CAPABILITIES.md) for
missing language support.

## License

Original work uses the [BSD 3-Clause License](LICENSE). The
[Agent Temper bundle](.agent-temper/SOURCE.md) retains its own notice.

See the [maintenance checklist](docs/MAINTENANCE.md) for local candidate verification and release boundaries.
