.PHONY: check fmt rust-check go-check docs-check fingerprint-check

check: rust-check go-check docs-check fingerprint-check

fmt:
	cargo fmt --all
	cd go && go fmt ./...

rust-check:
	cargo metadata --locked --format-version 1 >/dev/null
	cargo fmt --all --check
	cargo clippy --workspace --all-targets --all-features -- -D warnings
	cargo test --workspace
	RUSTDOCFLAGS="-D warnings" cargo doc --workspace --no-deps

go-check:
	test -z "$$(cd go && gofmt -l .)"
	cd go && go list ./... >/dev/null
	cd go && go vet ./...
	cd go && go test ./...

docs-check: scripts/check-docs.sh scripts/tests/check-docs_test.sh scripts/tests/milestone-prompts_test.sh
	./scripts/check-docs.sh
	./scripts/tests/check-docs_test.sh
	./scripts/tests/milestone-prompts_test.sh

fingerprint-check: scripts/worktree-fingerprint.sh scripts/tests/worktree-fingerprint_test.sh
	./scripts/tests/worktree-fingerprint_test.sh
