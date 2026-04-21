SCRIPT := ./scripts/cleanup_tmp.sh
TEST_SUITE := tests/cleanup_tmp.bats

.PHONY: test lint

test:
	bats $(TEST_SUITE)

lint:
	bash -n $(SCRIPT)
