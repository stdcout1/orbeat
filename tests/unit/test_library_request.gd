extends TestCase

var offer: Dictionary


func before_each() -> void:
	var digest := "d".repeat(64)
	offer = {
		"digest": digest,
		"map_id": "full.easy",
		"title": "Station",
		"key": LibraryShare.course_key(digest, "full.easy"),
		"duration_ms": 10000,
		"sha256": "a".repeat(64),
		"size": 3600,
	}


func test_pages_must_match_the_request_and_contain_distinct_downloadable_offers() -> void:
	var client := LibraryRequest.new()
	client._command = {"type": "list", "offset": 12}
	var page := {"type": "page", "offset": 12, "total": 13, "items": [offer]}
	assert_false(client._response({"type": "send"}))
	assert_false(client._response(page.merged({"offset": 0}, true)))
	assert_false(client._response(page.merged({"total": 14}, true)))
	assert_false(client._response(page.merged({"total": 14, "items": [offer, offer]}, true)))
	assert_false(client._response(page.merged({"items": [null]}, true)))
	assert_true(client._response(page))


func test_no_file_substitution_or_unconfirmed_publication() -> void:
	var client := LibraryRequest.new()
	client.offer = offer
	client._command = {"type": "get", "digest": offer.digest}
	client._phase = LibraryRequest.Phase.WAITING
	var other := offer.merged({"sha256": "b".repeat(64)}, true)
	assert_false(client._response({"type": "file", "offer": other}))
	assert_true(client._response({"type": "file", "offer": offer}))
	client = LibraryRequest.new()
	client._command = {"type": "put", "offer": offer, "permission": true}
	client._phase = LibraryRequest.Phase.WAITING
	client.offer = offer
	var published := {"type": "published", "offer": offer}
	assert_false(client._response(published))
	assert_true(client._response({"type": "send"}))
	assert_false(client._response(published))
	client._phase = LibraryRequest.Phase.CONFIRMING
	assert_false(client._response({"type": "published", "offer": other}))
	assert_true(client._response(published))
