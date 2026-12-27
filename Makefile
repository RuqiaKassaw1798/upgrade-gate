
.PHONY: build test storage-check check

build:
	forge build

test:
	forge test -vv

storage-check:
	./scripts/check-storage-layout.sh VaultV1 VaultV2
	./scripts/check-storage-layout.sh VaultV2 VaultV3

check: build storage-check test
