#!/bin/bash

set -e
set -u
set -o pipefail
cd "$(dirname $0)"
set -x

psql -t -c 'SELECT version()'

# todo: adopt set of feeds from https://github.com/MobilityData/gtfs-validator/issues/2079

./calendar-dates-only.sh
./sample-gtfs-feed.sh
./amtrak-gtfs-2021-10-06.sh
./postgraphile.sh
./routes-without-agency-id.sh
./stops-without-level-id.sh
./invalid-empty-agency-id.sh
./single-agency-without-agency-id.sh
./multiple-schemas.sh
./shapes-srid.sh

echo -e "\n\n✔︎ tests passing"
