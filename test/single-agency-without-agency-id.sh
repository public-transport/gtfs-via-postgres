#!/bin/bash

set -e
set -u
set -o pipefail
cd "$(dirname $0)"
set -x

# Refer to https://github.com/public-transport/gtfs-via-postgres/issues/73 for context.
# The GTFS spec allows agency.agency_id to be empty if there is exactly one agency in the feed.

psql -c 'create database single_agency_without_agency_id'
export PGDATABASE='single_agency_without_agency_id'

../cli.js -d --trips-without-shape-id -s -- \
	single-agency-without-agency-id/*.txt \
	| sponge | psql -b

agency_rows="$(psql --csv -t -c 'SELECT agency_id, agency_name FROM agency')"
if [[ "$agency_rows" != "default-agency,Minimal Transit Agency" ]]; then
	echo "invalid agency rows: $agency_rows" 1>&2
	exit 1
fi

nr_of_arrs_deps="$(psql --csv -t -c "SELECT count(*) FROM arrivals_departures WHERE agency_id = 'default-agency'")"
if [[ "$nr_of_arrs_deps" == "0" ]]; then
	echo "no arrivals_departures with agency_id = default-agency" 1>&2
	exit 1
fi

echo 'works ✔'
