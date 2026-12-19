.PHONY: setup analyze test web serve docker clean

setup:
	flutter pub get

analyze:
	flutter analyze --no-fatal-infos

test:
	flutter test

web:
	bash scripts/build.sh

serve:
	node server/server.mjs

docker:
	docker build -t flashshare .

clean:
	flutter clean
