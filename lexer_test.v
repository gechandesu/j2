module j2

import os
import strings
import testutil

const testdata_dir = os.join_path(@VMODROOT, 'tests', 'testdata')
const lexer_input_dir = os.join_path(testdata_dir, 'lexer-inputs')
const snapshot_dir = os.join_path(testdata_dir, 'snapshots')

fn test_lexer() {
	inputs := testutil.corpus_inputs(lexer_input_dir) or {
		assert false, 'failed to list inputs: ${err}'
		return
	}
	assert inputs.len > 0, 'no input files found in ${lexer_input_dir}'

	mut failures := []string{}
	for input_path in inputs {
		input_name := os.file_name(input_path)
		input := testutil.parse_test_input_file(input_path) or {
			failures << '${input_name}: failed to parse input: ${err}'
			continue
		}

		// Build config from settings
		mut syntax_cfg := default_syntax()
		mut whitespace_cfg := default_whitespace()
		settings := input.settings
		if settings.markers.any(it != '') {
			syntax_cfg.block_start = settings.markers[0]
			syntax_cfg.block_end = settings.markers[1]
			syntax_cfg.var_start = settings.markers[2]
			syntax_cfg.var_end = settings.markers[3]
			syntax_cfg.comment_start = settings.markers[4]
			syntax_cfg.comment_end = settings.markers[5]
		}
		if settings.line_statement_prefix != '' {
			syntax_cfg.line_statement_prefix = settings.line_statement_prefix
		}
		if settings.line_comment_prefix != '' {
			syntax_cfg.line_comment_prefix = settings.line_comment_prefix
		}
		whitespace_cfg.keep_trailing_newline = settings.keep_trailing_newline
		whitespace_cfg.lstrip_blocks = settings.lstrip_blocks
		whitespace_cfg.trim_blocks = settings.trim_blocks

		tokens := tokenize(input.template, syntax_cfg, whitespace_cfg) or {
			failures << '${input_name}: lexer error: ${err}'
			continue
		}

		// Format output like Rust's stringify_tokens
		actual := stringify_tokens(tokens, input.template)

		snapshot_path := testutil.snapshot_path(snapshot_dir, 'test_lexer__lexer', input_path)
		snapshot := testutil.parse_snapshot_file(snapshot_path) or {
			failures << '${input_name}: snapshot not found: ${snapshot_path}\nActual output:\n${actual}'
			continue
		}

		// Insta snapshots may have a trailing blank line, our output may not
		expected := testutil.normalize_output(snapshot.expected)
		actual_norm := testutil.normalize_output(actual)
		if actual_norm != expected {
			failures << '${input_name}: output mismatch\n${diff_strings(expected, actual_norm)}'
		}
	}
	assert failures.len == 0, failures.join('\n')
}

// stringify_tokens formats tokens the way Rust's test does.
fn stringify_tokens(tokens []Token, source string) string {
	mut sb := strings.new_builder(256)
	for tok in tokens {
		sb.write_string(tok.format_for_snapshot(source))
		sb.write_string('\n')
	}
	return sb.str()
}

// diff_strings returns a simple diff for debugging.
fn diff_strings(expected string, actual string) string {
	mut out := testutil.diff(expected, actual)
	expected_lines := expected.split('\n')
	actual_lines := actual.split('\n')
	for i := 0; i < expected_lines.len || i < actual_lines.len; i++ {
		exp_line := if i < expected_lines.len { expected_lines[i] } else { '' }
		act_line := if i < actual_lines.len { actual_lines[i] } else { '' }
		if exp_line != act_line {
			out += '\nFirst diff at line ${i + 1}:\n  expected: ${lexer_quote(exp_line)}\n  actual:   ${lexer_quote(act_line)}\n'
			break
		}
	}
	return out
}

struct ExpectedToken {
	typ   TokenType
	value string
}

// test_lexer_basic is a simple sanity check.
fn test_lexer_basic() {
	tokens := tokenize('Hello {{ name }}!', default_syntax(), default_whitespace())!
	expected := [
		ExpectedToken{.template_data, 'Hello '},
		ExpectedToken{.variable_start, '{{'},
		ExpectedToken{.ident, 'name'},
		ExpectedToken{.variable_end, '}}'},
		ExpectedToken{.template_data, '!'},
	]
	assert tokens.len == expected.len, 'expected ${expected.len} tokens, got ${tokens.len}'
	for i, exp in expected {
		assert tokens[i].typ == exp.typ && tokens[i].value == exp.value, 'token ${i}: expected ${exp.typ}(${lexer_quote(exp.value)}), got ${tokens[i]}'
	}
}

struct EscapeCase {
	name        string
	template    string
	expected    string
	expect_fail bool
}

fn test_lexer_string_escape_compatibility() {
	cases := [
		EscapeCase{
			name:     'unknown escape is preserved'
			template: "{{ '\\s' }}"
			expected: '\\s'
		},
		EscapeCase{
			name:     'octal escape'
			template: "{{ '\\1' }}"
			expected: '\x01'
		},
		EscapeCase{
			name:     'multi-digit octal escape'
			template: "{{ '\\123' }}"
			expected: 'S'
		},
		EscapeCase{
			name:     'hex escape'
			template: "{{ '\\x41' }}"
			expected: 'A'
		},
		EscapeCase{
			name:        'invalid octal overflow'
			template:    "{{ '\\400' }}"
			expect_fail: true
		},
	]

	for c in cases {
		tokens := tokenize(c.template, default_syntax(), default_whitespace()) or {
			assert c.expect_fail, '${c.name}: unexpected lexer error: ${err}'
			continue
		}
		assert !c.expect_fail, '${c.name}: expected lexer error for template ${lexer_quote(c.template)}'

		string_tokens := tokens.filter(it.typ == .string)
		assert string_tokens.len == 1, '${c.name}: expected exactly one string token, got ${string_tokens.len}'
		got := string_tokens[0].value
		assert got == c.expected, '${c.name}: unexpected string token value: got ${lexer_quote(got)}, want ${lexer_quote(c.expected)}'
	}
}

fn test_lexer_unexpected_character_reports_rune() {
	tokenize('{{\u00a0name }}', default_syntax(), default_whitespace()) or {
		assert err.msg().contains("unexpected character '\\u00a0'"), 'expected the character in the error, got ${err}'
		return
	}
	assert false, 'expected lexer error for a non-breaking space in a variable block'
}
