'use strict'

const {strictEqual} = require('assert')
const pkg = require('../package.json')

const afterAll = (opt) => {
	strictEqual(typeof opt.importStart, 'number', 'opt.importStart must be a number')
	if ('feedDigest' in opt && opt.feedDigest !== null) {
		strictEqual(typeof opt.feedDigest, 'string', 'opt.feedDigest must be a string or null')
		strictEqual(opt.feedDigest.length, 8, 'opt.feedDigest must be exactly 8 characters long')
	}

	// todo: escape properly
	return `\
CREATE OR REPLACE FUNCTION "${opt.schema}".gtfs_data_imported_at ()
RETURNS TIMESTAMP WITH TIME ZONE
LANGUAGE SQL
IMMUTABLE
BEGIN ATOMIC
	SELECT '${new Date(opt.importStart).toISOString()}'::timestamp with time zone;
END;

CREATE OR REPLACE FUNCTION "${opt.schema}".gtfs_feed_digest ()
RETURNS TEXT
LANGUAGE SQL
IMMUTABLE
BEGIN ATOMIC
	SELECT '${opt.feedDigest}';
END;

CREATE OR REPLACE FUNCTION "${opt.schema}".gtfs_via_postgres_version ()
RETURNS TEXT
LANGUAGE SQL
IMMUTABLE
BEGIN ATOMIC
	SELECT '${pkg.version}';
END;

CREATE OR REPLACE FUNCTION "${opt.schema}".gtfs_via_postgres_options ()
RETURNS jsonb
LANGUAGE SQL
IMMUTABLE
BEGIN ATOMIC
	SELECT '${JSON.stringify(opt).replace(/'/g, `''`)}'::jsonb;
END;
`
}

module.exports = {
	afterAll,
}
