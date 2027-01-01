module j2

pub struct Span {
pub:
	start_line   u16
	start_col    u16
	start_offset u32
	end_line     u16
	end_col      u16
	end_offset   u32
}

pub struct SyntaxConfig {
pub mut:
	block_start           string = '{%'
	block_end             string = '%}'
	var_start             string = '{{'
	var_end               string = '}}'
	comment_start         string = '{#'
	comment_end           string = '#}'
	line_statement_prefix string
	line_comment_prefix   string
}

pub fn default_syntax() SyntaxConfig {
	return SyntaxConfig{}
}

pub struct WhitespaceConfig {
pub mut:
	keep_trailing_newline bool
	lstrip_blocks         bool
	trim_blocks           bool
}

pub fn default_whitespace() WhitespaceConfig {
	return WhitespaceConfig{}
}
