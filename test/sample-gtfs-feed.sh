#!/bin/bash

set -e
set -u
set -o pipefail
cd "$(dirname $0)"
set -x

env | grep '^PG' || true

psql -c 'create database sample_gtfs_feed'
export PGDATABASE='sample_gtfs_feed'

export GTFS_FEED_DIGEST=a1b2d3d4

# --lower-case-lang-codes: Even though sample-gtfs-feed@0.11.2 *does not* contain invalid-case language codes (e.g. de_aT or de-at), we check that with --lower-case-lang-codes valid ones are still accepted.
../cli.js -d --import-metadata \
	--schema sample \
	--trips-without-shape-id \
	--lower-case-lang-codes \
	--route-types-schemes google-extended,french-carpooling,otp-carpooling \
	-- \
	../node_modules/sample-gtfs-feed/gtfs/agency.txt \
	../node_modules/sample-gtfs-feed/gtfs/calendar.txt \
	../node_modules/sample-gtfs-feed/gtfs/calendar_dates.txt \
	../node_modules/sample-gtfs-feed/gtfs/frequencies.txt \
	../node_modules/sample-gtfs-feed/gtfs/stops.txt \
	../node_modules/sample-gtfs-feed/gtfs/routes.txt \
	../node_modules/sample-gtfs-feed/gtfs/trips.txt \
	../node_modules/sample-gtfs-feed/gtfs/stop_times.txt \
	../node_modules/sample-gtfs-feed/gtfs/levels.txt \
	../node_modules/sample-gtfs-feed/gtfs/pathways.txt \
	../node_modules/sample-gtfs-feed/gtfs/translations.txt \
	| sponge | psql -b

digest=$(psql --csv -t -c 'SELECT sample.gtfs_feed_digest()' | head -n 1)
if [[ "$digest" != "$GTFS_FEED_DIGEST" ]]; then
	echo "invalid gtfs_feed_digest(): $digest" 1>&2
	exit 1
fi

query=$(cat << EOF
select extract(epoch from t_arrival)::integer as t_arrival
from sample.arrivals_departures
where route_id = 'D'
order by t_arrival
EOF
)

arr1=$(psql --csv -t -c "$query" | head -n 1)
if [[ "$arr1" != "1553993700" ]]; then
	echo "invalid 1st t_arrival: $arr1" 1>&2
	exit 1
fi

arr2=$(psql --csv -t -c "$query" | head -n 2 | tail -n 1)
if [[ "$arr2" != "1553994180" ]]; then
	echo "invalid 2nd t_arrival: $arr2" 1>&2
	exit 1
fi

arrs_deps_b_downtown_on_working_days=$(cat << EOF
	SELECT
		stop_sequence,
		extract(epoch from t_arrival)::integer as arr,
		extract(epoch from t_departure)::integer as dep,
		frequencies_row, frequencies_it
	FROM sample.arrivals_departures
	WHERE trip_id = 'b-downtown-on-working-days'
	ORDER BY t_departure
	LIMIT 2
EOF
)
freq_arr_dep1=$(psql --csv -t -c "$arrs_deps_b_downtown_on_working_days" | head -n 1)
if [[ "$freq_arr_dep1" != "1,1552028340,1552028400,1,1" ]]; then
	echo "invalid/missing frequencies-based arrival/departure: $freq_arr_dep1" 1>&2
	exit 1
fi
freq_arr_dep2=$(psql --csv -t -c "$arrs_deps_b_downtown_on_working_days" | head -n 2 | tail -n 1)
if [[ "$freq_arr_dep2" != "1,1552028640,1552028700,1,2" ]]; then
	echo "invalid/missing frequencies-based arrival/departure: $freq_arr_dep2" 1>&2
	exit 1
fi

cons_b_downtown_on_working_days=$(cat << EOF
	SELECT
		from_stop_sequence,
		extract(epoch from t_departure)::integer as dep,
		to_stop_sequence,
		extract(epoch from t_arrival)::integer as arr
	FROM sample.connections
	WHERE trip_id = 'b-downtown-on-working-days'
	ORDER BY t_departure
	LIMIT 1
EOF
)
freq_con1=$(psql --csv -t -c "$cons_b_downtown_on_working_days")
if [[ "$freq_con1" != "1,1552028400,3,1552028760" ]]; then
	echo "invalid/missing frequencies-based connection: $freq_con1" 1>&2
	exit 1
fi

connection_during_dst=$(cat << EOF
	SELECT
		from_stop_sequence,
		extract(epoch from t_departure)::integer as dep
	FROM sample.connections
	WHERE trip_id = 'during-dst-1'
	AND t_departure = '2019-03-31T01:58+01'
EOF
)
dst1=$(psql --csv -t -c "$connection_during_dst" | head -n 1)
if [[ "$dst1" != "0,1553993880" ]]; then
	echo "invalid/missing DST t_departure: $dst1" 1>&2
	exit 1
fi

airport_levels=$(cat << EOF
	SELECT
		level_id,
		level_index,
		level_name
	FROM sample.levels
	WHERE level_id LIKE 'airport-%'
	ORDER BY level_index
	LIMIT 1
EOF
)
lvl1=$(psql --csv -t -c "$airport_levels" | head -n 1)
if [[ "$lvl1" != "airport-level-0,0,ground level" ]]; then
	echo "invalid/missing lowest airport-% level: $lvl1" 1>&2
	exit 1
fi

airportPathway=$(cat << EOF
	SELECT
		pathway_mode,
		is_bidirectional
	FROM sample.pathways
	WHERE from_stop_id = 'airport-entrance'
	AND to_stop_id = 'airport-1-access'
	LIMIT 1
EOF
)
pw1=$(psql --csv -t -c "$airportPathway" | head -n 1)
if [[ "$pw1" != "escalator,f" ]]; then
	echo "invalid/missing DST t_departure: $pw1" 1>&2
	exit 1
fi

timepoint_exact=$(cat << EOF
	SELECT timepoint
	FROM sample.stop_times
	WHERE timepoint = 'exact'
	AND stop_sequence_consec = 0
	LIMIT 1
EOF
)
exact1=$(psql --csv -t -c "$timepoint_exact" | head -n 1)
if [[ "$exact1" != "exact" ]]; then
	echo "invalid/missing DST t_departure: $exact1" 1>&2
	exit 1
fi

# assert that `row_exists()` works as intended
row_exists_test_query=$(cat << EOF
SELECT
	sample.row_exists('stops', 'stop_id', 'airport-2-boarding', NULL, NULL) AS stop_id_1,
	sample.row_exists('stops', 'stop_name', 'pl. 2 boarding', NULL, NULL) AS stop_name_1,
	sample.row_exists('stops', 'stop_id', 'non-existent', NULL, NULL) AS stop_id_2,
	sample.row_exists('stops', 'stop_name', 'non-existent', NULL, NULL) AS stop_name_2,
	sample.row_exists('stops', 'stop_id', 'airport-2', 'parent_station', 'airport') AS stop_id_parent_1, -- with valid parent_station
	sample.row_exists('stops', 'stop_name', 'Platform 2', 'parent_station', 'airport') AS stop_name_parent_1, -- with valid parent_station
	sample.row_exists('stops', 'stop_id', 'airport-2', 'parent_station', 'non-existent') AS stop_id_parent_2, -- with invalid parent_station
	sample.row_exists('stops', 'stop_name', 'Platform 2', 'parent_station', 'non-existent') AS stop_name_parent_2 -- with invalid parent_station
	-- todo: assert that it fails with 2 rows
EOF
)
row_exists_test_results="$(psql --csv -c "$row_exists_test_query")"
row_exists_test_expected=$(cat << EOF
stop_id_1,stop_name_1,stop_id_2,stop_name_2,stop_id_parent_1,stop_name_parent_1,stop_id_parent_2,stop_name_parent_2
t,t,f,f,t,t,f,f
EOF
)
if [[ "$row_exists_test_results" != "$row_exists_test_expected" ]]; then
	echo "unexpected row_exists() test results" 1>&2
	exit 1
fi
row_exists_invalid_col_test_1_query=$(cat << EOF
SELECT sample.row_exists('stops', 'stop_id', 'airport-2', 'non-existent', 'airport') AS stop_id_col_1 -- with invalid column B, should fail
EOF
)
if psql --csv --quiet -c "$row_exists_invalid_col_test_1_query" &>/dev/null; then
	echo "row_exists() did not fail despite invalid column B" 1>&2
	exit 1
fi
row_exists_invalid_col_test_2_query=$(cat << EOF
SELECT sample.row_exists('stops', 'stop_name', 'Platform 2', 'non-existent', 'airport') AS stop_name_col_1 -- with invalid column B, should fail
EOF
)
if psql --csv --quiet -c "$row_exists_invalid_col_test_2_query" &>/dev/null; then
	echo "row_exists() did not fail despite invalid column B" 1>&2
	exit 1
fi

stops_translations=$(cat << EOF
	SELECT translation, language
	FROM sample.translations
	WHERE table_name = 'stops' AND field_name = 'stop_name'
	AND language = 'de-DE'
	AND record_id = 'airport-entrance'
EOF
)
airport_entrance_translation=$(psql --csv -t -c "$stops_translations")
if [[ "$airport_entrance_translation" != "Eingang,de-DE" ]]; then
	echo "invalid/missing stop translation: $airport_entrance_translation" 1>&2
	exit 1
fi

stops_translated=$(cat << EOF
	SELECT
		stop_id,
		stop_name,
		stop_name_lang
	FROM sample.stops_translated
	WHERE (stop_name_lang IS NULL or stop_name_lang = 'de-DE')
	AND stop_id = 'airport-entrance'
EOF
)
translated_airport_entrance=$(psql --csv -t -c "$stops_translated")
if [[ "$translated_airport_entrance" != "airport-entrance,Eingang,de-DE" ]]; then
	echo "invalid/missing translated stop: $translated_airport_entrance" 1>&2
	exit 1
fi

wheelchair_accessible_arrs_deps_query=$(cat << EOF
SELECT DISTINCT ON (trip_id)
	trip_id, wheelchair_accessible
FROM sample.arrivals_departures
WHERE route_id = ANY(ARRAY['A', 'B'])
ORDER BY trip_id
EOF
)
wheelchair_accessible_arrs_deps_rows="$(psql --csv -t -c "$wheelchair_accessible_arrs_deps_query")"
wheelchair_accessible_arrs_deps_expected=$(cat << EOF
a-downtown-all-day,
a-outbound-all-day,
b-downtown-on-weekends,accessible
b-downtown-on-working-days,accessible
b-outbound-on-weekends,unknown
b-outbound-on-working-days,unknown
EOF
)
if [[ "$wheelchair_accessible_arrs_deps_rows" != "$wheelchair_accessible_arrs_deps_expected" ]]; then
	echo "arrivals_departures: invalid wheelchair_accessible values" 1>&2
	exit 1
fi

bikes_allowed_arrs_deps_query=$(cat << EOF
SELECT DISTINCT ON (trip_id)
	trip_id, bikes_allowed
FROM sample.arrivals_departures
WHERE route_id = ANY(ARRAY['A', 'B'])
ORDER BY trip_id
EOF
)
bikes_allowed_arrs_deps_rows="$(psql --csv -t -c "$bikes_allowed_arrs_deps_query")"
bikes_allowed_arrs_deps_expected=$(cat << EOF
a-downtown-all-day,
a-outbound-all-day,
b-downtown-on-weekends,unknown
b-downtown-on-working-days,unknown
b-outbound-on-weekends,allowed
b-outbound-on-working-days,allowed
EOF
)
if [[ "$bikes_allowed_arrs_deps_rows" != "$bikes_allowed_arrs_deps_expected" ]]; then
	echo "arrivals_departures: invalid bikes_allowed values" 1>&2
	exit 1
fi

frequencies_it_query=$(cat << EOF
SELECT t_departure, stop_sequence, stop_id, frequencies_it
FROM sample.arrivals_departures
WHERE trip_id = 'b-downtown-on-working-days' AND "date" = '2019-05-29' AND frequencies_it = 3
EOF
)
frequencies_it_rows="$(psql --csv -t -c "$frequencies_it_query")"
frequencies_it_expected=$(cat << EOF
2019-05-29 08:10:00+02,1,airport,3
2019-05-29 08:18:00+02,3,lake,3
2019-05-29 08:27:00+02,5,center,3
EOF
)
if [[ "$frequencies_it_rows" != "$frequencies_it_expected" ]]; then
	echo "arrivals_departures with frequencies_it=3" 1>&2
	exit 1
fi

frequencies_it_connections_query=$(cat << EOF
SELECT from_stop_sequence, t_departure, t_arrival, frequencies_it
FROM sample.connections
WHERE trip_id = 'b-downtown-on-working-days'
AND "date" = '2019-03-08'
AND frequencies_row = 1
ORDER BY t_departure ASC
LIMIT 3
EOF
)
frequencies_it_connections_rows="$(psql --csv -t -c "$frequencies_it_connections_query")"
frequencies_it_connections_expected=$(cat << EOF
1,2019-03-08 08:00:00+01,2019-03-08 08:06:00+01,1
1,2019-03-08 08:05:00+01,2019-03-08 08:11:00+01,2
3,2019-03-08 08:08:00+01,2019-03-08 08:16:00+01,1
EOF
)
if [[ "$frequencies_it_connections_rows" != "$frequencies_it_connections_expected" ]]; then
	echo "first 3 connections by t_departure" 1>&2
	exit 1
fi

stops_translated_query=$(cat << EOF
SELECT
	stop_id,
	stop_name, stop_name_lang,
	stop_desc, stop_desc_lang,
	stop_url, stop_url_lang
FROM sample.stops_translated
WHERE stop_id LIKE 'airport%'
EOF
)
stops_translated_rows="$(psql --csv -t -c "$stops_translated_query")"
stops_translated_expected=$(cat << EOF
airport,International Airport (ABC),,train station at the Internationl Airport (ABC),,https://fta.example.org/stations/airport.html,
airport-1,Gleis 1,de-DE,Platform 1,,,
airport-1-access,,,,,,
airport-2,Platform 2,,Platform 2,,,
airport-2-access,,,,,,
airport-2-boarding,pl. 2 boarding,,platform 2 boarding area,,,
airport-entrance,Eingang,de-DE,,,,
airport-entrance,Entrada,es-ES,,,,
EOF
)
if [[ "$stops_translated_rows" != "$stops_translated_expected" ]]; then
	echo "stops_translated with stop_id=airport*" 1>&2
	exit 1
fi

insert_carpooling_routes=$(cat << EOF
	INSERT INTO sample.routes (
		route_id,
		agency_id,
		route_type
	)
	VALUES
		-- used by the French NAP [1]
		-- [1] https://github.com/google/transit/issues/430#issuecomment-4432430607
		('carpooling-route-a', 'FTA', '1550'),
		-- used by OTP [1] and Amarillo [2]
		-- [1] https://github.com/opentripplanner/OpenTripPlanner/pull/4641
		-- [2] https://github.com/mfdz/amarillo/blob/0f10cc70c574fa413c9b30d22bcd69fa4f5f5125/amarillo/services/gtfs_constants.py#L4
		('carpooling-route-b', 'FTA', '1551'),
		('carpooling-route-c', 'FTA', '1560')
EOF
)
psql --csv -t -c "$insert_carpooling_routes"

# --------------------

# rename schema, check that function-based features to still work
psql -c 'ALTER SCHEMA sample RENAME TO sample_2'

digest_2=$(psql --csv -t -c 'SELECT sample_2.gtfs_feed_digest()' | head -n 1)
if [[ "$digest_2" != "$GTFS_FEED_DIGEST" ]]; then
	echo "invalid gtfs_feed_digest(): $digest_2" 1>&2
	exit 1
fi

frequencies_it_query_2=$(cat << EOF
SELECT t_departure, stop_sequence, stop_id, frequencies_it
FROM sample_2.arrivals_departures
WHERE trip_id = 'b-downtown-on-working-days' AND "date" = '2019-05-29' AND frequencies_it = 3
EOF
)
frequencies_it_rows_2="$(psql --csv -t -c "$frequencies_it_query_2")"
if [[ "$frequencies_it_rows_2" != "$frequencies_it_expected" ]]; then
	echo "arrivals_departures with frequencies_it=3" 1>&2
	exit 1
fi

# todo: handle schema renames
# row_exists_test_query_2=$(cat << EOF
# SELECT
# 	sample_2.row_exists('stops', 'stop_id', 'airport-2-boarding', NULL, NULL) AS stop_id_1,
# 	sample_2.row_exists('stops', 'stop_id', 'non-existent', NULL, NULL) AS stop_id_2
# EOF
# )
# row_exists_test_expected_2=$(cat << EOF
# stop_id_1,stop_id_2
# t,f
# EOF
# )
# row_exists_test_results_2="$(psql --csv -c "$row_exists_test_query_2")"
# if [[ "$row_exists_test_results_2" != "$row_exists_test_expected_2" ]]; then
# 	echo "unexpected row_exists() test results" 1>&2
# 	exit 1
# fi

stops_translated_query_2=$(cat << EOF
SELECT
	stop_id,
	stop_name, stop_name_lang,
	stop_desc, stop_desc_lang,
	stop_url, stop_url_lang
FROM sample_2.stops_translated
WHERE stop_id LIKE 'airport%'
EOF
)
stops_translated_rows_2="$(psql --csv -t -c "$stops_translated_query_2")"
if [[ "$stops_translated_rows_2" != "$stops_translated_expected" ]]; then
	echo "stops_translated with stop_id=airport*" 1>&2
	exit 1
fi

echo 'works ✔'
