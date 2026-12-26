.PHONY: up drills test down

up:      ## build the servers, Kafka, its topics and its users
	@scripts/up.sh
drills:  ## break it in six ways, one after the other
	@failed=0; for drill in drills/[1-6]*.sh; do $$drill || failed=1; done; exit $$failed
test:    ## test the part that counts the messages
	@docker run --rm --entrypoint python kafka-lab-client -m unittest
down:    ## remove everything again
	@scripts/down.sh
