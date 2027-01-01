module testutil

fn test_parse_template_input_and_settings() {
	input := parse_test_input('{"name":"Ada","\$settings":{"trim_blocks":true,"undefined":"strict"}}\n---\nHello {{ name }}\n')!
	assert input.template == 'Hello {{ name }}\n'
	assert input.context['name'] == 'Ada'
	assert '\$settings' !in input.context
	assert input.settings.trim_blocks
	assert input.settings.undefined == 'strict'
}

fn test_parse_snapshot_preserves_body() {
	snapshot := parse_snapshot('---\nsource: "test.rs"\n---\nHello\nAda\n')
	assert snapshot.meta['source'] == 'test.rs'
	assert snapshot.expected == 'Hello\nAda\n'
	assert compare_output(snapshot.expected, 'Hello\nAda')
}

fn test_error_comparison_matches_error_class() {
	assert compare_error_output('!!!ERROR!!!\n\ndetail\n', '!!!ERROR!!!\n\nother\n')
	assert !compare_error_output('!!!SYNTAX ERROR!!!\n', '!!!ERROR!!!\n')
}
