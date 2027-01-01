module j2

interface Node {
	span() Span
}

interface Stmt {
	Node
	stmt()
}

interface Expr {
	Node
	expr()
}

struct TemplateNode {
pub:
	children []Stmt
	span_    Span
}

struct EmitRaw {
pub:
	raw   string
	span_ Span
}

struct EmitExpr {
pub:
	expr  Expr
	span_ Span
}

struct ForLoop {
pub:
	target      Expr
	iter        Expr
	filter_expr ?Expr
	recursive   bool
	body        []Stmt
	else_body   []Stmt
	span_       Span
}

struct IfCond {
pub:
	expr       Expr
	true_body  []Stmt
	false_body []Stmt
	span_      Span
}

struct Assignment {
pub:
	target Expr
	value  Expr
}

struct WithBlock {
pub:
	assignments []Assignment
	body        []Stmt
	span_       Span
}

struct Set {
pub:
	target Expr
	expr   Expr
	span_  Span
}

struct SetBlock {
pub:
	target Expr
	filter ?Expr
	body   []Stmt
	span_  Span
}

struct AutoEscapeNode {
pub:
	enabled Expr
	body    []Stmt
	span_   Span
}

struct FilterBlock {
pub:
	filter Expr
	body   []Stmt
	span_  Span
}

struct Block {
pub:
	name     string
	required bool
	body     []Stmt
	span_    Span
}

struct Extends {
pub:
	name  Expr
	span_ Span
}

struct Include {
pub:
	name           Expr
	ignore_missing bool
	span_          Span
}

struct Import {
pub:
	expr  Expr
	name  Expr
	span_ Span
}

struct ImportName {
pub:
	name  Expr
	alias ?Expr
}

struct FromImport {
pub:
	expr  Expr
	names []ImportName
	span_ Span
}

struct Macro {
pub:
	name     string
	args     []Expr
	defaults []Expr
	body     []Stmt
	span_    Span
}

struct CallBlock {
pub:
	call       Call
	call_span  Span
	macro_decl Macro
	macro_span Span
	span_      Span
}

struct Do {
pub:
	call      Call
	call_span Span
	span_     Span
}

struct Continue {
pub:
	span_ Span
}

struct Break {
pub:
	span_ Span
}

struct Var {
pub:
	id    string
	span_ Span
}

enum ConstKind {
	none
	bool_
	string
	int_
	float_
	big
}

struct Const {
pub:
	kind         ConstKind
	bool_value   bool
	string_value string
	int_value    i64
	float_value  f64
	big_value    string
	span_        Span
}

enum UnaryOpKind {
	not
	neg
}

struct UnaryOp {
pub:
	op    UnaryOpKind
	expr  Expr
	span_ Span
}

enum CompareOpKind {
	eq
	ne
	lt
	lte
	gt
	gte
	in_
	not_in
}

struct CompareOp {
pub:
	op   CompareOpKind
	expr Expr
}

enum BinOpKind {
	eq
	ne
	lt
	lte
	gt
	gte
	sc_and
	sc_or
	add
	sub
	mul
	div
	floor_div
	rem
	pow
	concat
	in_
}

struct BinOp {
pub:
	op    BinOpKind
	left  Expr
	right Expr
	span_ Span
}

struct Compare {
pub:
	expr  Expr
	ops   []CompareOp
	span_ Span
}

struct IfExpr {
pub:
	test_expr  Expr
	true_expr  Expr
	false_expr ?Expr
	span_      Span
}

struct CallArg {
pub:
	kind  CallArgKind
	name  string
	value Expr
}

enum CallArgKind {
	pos
	kwarg
	pos_splat
	kwarg_splat
}

struct Filter {
pub:
	name  string
	expr  ?Expr
	args  []CallArg
	span_ Span
}

struct Test {
pub:
	name  string
	expr  Expr
	args  []CallArg
	span_ Span
}

struct GetAttr {
pub:
	expr  Expr
	name  string
	span_ Span
}

struct GetItem {
pub:
	expr           Expr
	subscript_expr Expr
	span_          Span
}

struct Slice {
pub:
	expr  Expr
	start ?Expr
	stop  ?Expr
	step  ?Expr
	span_ Span
}

struct Call {
pub:
	expr  Expr
	args  []CallArg
	span_ Span
}

struct List {
pub:
	items []Expr
	span_ Span
}

struct Tuple {
pub:
	items []Expr
	span_ Span
}

struct Map {
pub:
	keys   []Expr
	values []Expr
	span_  Span
}

fn (n TemplateNode) span() Span { return n.span_ }

fn (n TemplateNode) stmt() {}

fn (n EmitRaw) span() Span { return n.span_ }

fn (n EmitRaw) stmt() {}

fn (n EmitExpr) span() Span { return n.span_ }

fn (n EmitExpr) stmt() {}

fn (n ForLoop) span() Span { return n.span_ }

fn (n ForLoop) stmt() {}

fn (n IfCond) span() Span { return n.span_ }

fn (n IfCond) stmt() {}

fn (n WithBlock) span() Span { return n.span_ }

fn (n WithBlock) stmt() {}

fn (n Set) span() Span { return n.span_ }

fn (n Set) stmt() {}

fn (n SetBlock) span() Span { return n.span_ }

fn (n SetBlock) stmt() {}

fn (n AutoEscapeNode) span() Span { return n.span_ }

fn (n AutoEscapeNode) stmt() {}

fn (n FilterBlock) span() Span { return n.span_ }

fn (n FilterBlock) stmt() {}

fn (n Block) span() Span { return n.span_ }

fn (n Block) stmt() {}

fn (n Extends) span() Span { return n.span_ }

fn (n Extends) stmt() {}

fn (n Include) span() Span { return n.span_ }

fn (n Include) stmt() {}

fn (n Import) span() Span { return n.span_ }

fn (n Import) stmt() {}

fn (n FromImport) span() Span { return n.span_ }

fn (n FromImport) stmt() {}

fn (n Macro) span() Span { return n.span_ }

fn (n Macro) stmt() {}

fn (n CallBlock) span() Span { return n.span_ }

fn (n CallBlock) stmt() {}

fn (n Do) span() Span { return n.span_ }

fn (n Do) stmt() {}

fn (n Continue) span() Span { return n.span_ }

fn (n Continue) stmt() {}

fn (n Break) span() Span { return n.span_ }

fn (n Break) stmt() {}

fn (n Var) span() Span { return n.span_ }

fn (n Var) expr() {}

fn (n Const) span() Span { return n.span_ }

fn (n Const) expr() {}

fn (n UnaryOp) span() Span { return n.span_ }

fn (n UnaryOp) expr() {}

fn (n BinOp) span() Span { return n.span_ }

fn (n BinOp) expr() {}

fn (n Compare) span() Span { return n.span_ }

fn (n Compare) expr() {}

fn (n IfExpr) span() Span { return n.span_ }

fn (n IfExpr) expr() {}

fn (n Filter) span() Span { return n.span_ }

fn (n Filter) expr() {}

fn (n Test) span() Span { return n.span_ }

fn (n Test) expr() {}

fn (n GetAttr) span() Span { return n.span_ }

fn (n GetAttr) expr() {}

fn (n GetItem) span() Span { return n.span_ }

fn (n GetItem) expr() {}

fn (n Slice) span() Span { return n.span_ }

fn (n Slice) expr() {}

fn (n Call) span() Span { return n.span_ }

fn (n Call) expr() {}

fn (n List) span() Span { return n.span_ }

fn (n List) expr() {}

fn (n Tuple) span() Span { return n.span_ }

fn (n Tuple) expr() {}

fn (n Map) span() Span { return n.span_ }

fn (n Map) expr() {}
