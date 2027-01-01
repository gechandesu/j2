module j2

// ObjectRepr indicates the natural representation of an object.
pub enum ObjectRepr {
	plain
	map_
	seq
	iterable
}

// UnknownMethodError is returned by `call_method` when the object does not
// implement a method. The engine then falls back to attribute lookup + call.
pub struct UnknownMethodError {
	Error
}

pub fn (e UnknownMethodError) msg() string {
	return 'unknown method'
}

// value_unknown_method_error returns the error that signals an unimplemented method.
pub fn value_unknown_method_error() IError {
	return UnknownMethodError{}
}

// value_is_unknown_method reports whether an error signals an unimplemented method.
pub fn value_is_unknown_method(err IError) bool {
	return err is UnknownMethodError
}

// Object is implemented by host and engine objects. Embed `ObjectBase` to get
// default implementations for all optional capabilities.
pub interface Object {
	get_attr(name string) Value
	object_repr() ObjectRepr
	is_callable() bool
	call(args []Value, kwargs map[string]Value) !Value
	call_method(name string, args []Value, kwargs map[string]Value) !Value
	// object_len returns -1 when the length is unknown.
	object_len() int
	iterate() ?[]Value
	get_item(key Value) ?Value
	keys() ?[]string
	to_map() ?map[string]Value
	to_str() string
	set_attr(name string, v Value) bool
	truth() ?bool
	is_pull() bool
	pull_next() ?Value
	pull_done() bool
	compare_to(other Object) ?int
	object_id() voidptr
}

pub struct ObjectBase {}

pub fn (b &ObjectBase) get_attr(name string) Value {
	return Value.undefined()
}

pub fn (b &ObjectBase) object_repr() ObjectRepr {
	return .plain
}

pub fn (b &ObjectBase) is_callable() bool {
	return false
}

pub fn (b &ObjectBase) call(args []Value, kwargs map[string]Value) !Value {
	return error('object is not callable')
}

pub fn (b &ObjectBase) call_method(name string, args []Value, kwargs map[string]Value) !Value {
	return value_unknown_method_error()
}

pub fn (b &ObjectBase) object_len() int {
	return -1
}

pub fn (b &ObjectBase) iterate() ?[]Value {
	return none
}

pub fn (b &ObjectBase) get_item(key Value) ?Value {
	return none
}

pub fn (b &ObjectBase) keys() ?[]string {
	return none
}

pub fn (b &ObjectBase) to_map() ?map[string]Value {
	return none
}

pub fn (b &ObjectBase) to_str() string {
	return '<object>'
}

pub fn (b &ObjectBase) set_attr(name string, v Value) bool {
	return false
}

pub fn (b &ObjectBase) truth() ?bool {
	return none
}

pub fn (b &ObjectBase) is_pull() bool {
	return false
}

pub fn (b &ObjectBase) pull_next() ?Value {
	return none
}

pub fn (b &ObjectBase) pull_done() bool {
	return true
}

pub fn (b &ObjectBase) compare_to(other Object) ?int {
	return none
}

// object_id returns an address that is unique for the embedding object.
pub fn (b &ObjectBase) object_id() voidptr {
	return voidptr(b)
}

// value_object_len returns the length of an object, or -1 if unknown.
pub fn value_object_len(o Object) int {
	n := o.object_len()
	if n >= 0 {
		return n
	}
	if keys := o.keys() {
		return keys.len
	}
	return -1
}

// value_object_truth reports whether an object is considered true.
pub fn value_object_truth(o Object) bool {
	if t := o.truth() {
		return t
	}
	if o.is_callable() {
		return true
	}
	n := value_object_len(o)
	if n >= 0 {
		return n > 0
	}
	return true
}

// value_iterate_object returns the values produced by iterating an object or none.
pub fn value_iterate_object(o Object) ?[]Value {
	if items := o.iterate() {
		return items
	}
	repr := o.object_repr()
	if repr == .map_ || repr == .plain {
		if keys := o.keys() {
			return keys.map(Value.from_string(it))
		}
	}
	return none
}

// IterableObject is a re-iterable lazy sequence.
struct IterableObject {
	ObjectBase
	maker fn () []Value = unsafe { nil }
}

fn (i &IterableObject) object_repr() ObjectRepr {
	return .iterable
}

fn (i &IterableObject) iterate() ?[]Value {
	return i.maker()
}

fn (i &IterableObject) to_str() string {
	return '<iterator>'
}

// Value.make_iterable creates a lazy sequence that calls `maker` on each iteration.
pub fn Value.make_iterable(maker fn () []Value) Value {
	return Value.from_object(&IterableObject{
		maker: maker
	})
}

struct OneShotState {
mut:
	items []Value
	pos   int
}

// OneShotIterator can only be consumed once; partially consumed items remain available.
struct OneShotIterator {
	ObjectBase
	state &OneShotState
}

fn (o &OneShotIterator) object_repr() ObjectRepr {
	return .iterable
}

fn (o &OneShotIterator) is_pull() bool {
	return true
}

fn (o &OneShotIterator) pull_next() ?Value {
	mut st := unsafe { o.state }
	if st.pos >= st.items.len {
		return none
	}
	item := st.items[st.pos]
	st.pos++
	return item
}

fn (o &OneShotIterator) pull_done() bool {
	return o.state.pos >= o.state.items.len
}

fn (o &OneShotIterator) iterate() ?[]Value {
	mut st := unsafe { o.state }
	items := st.items[st.pos..].clone()
	st.pos = st.items.len
	return items
}

fn (o &OneShotIterator) to_str() string {
	return '<iterator>'
}

// Value.make_one_shot_iterator creates an iterator whose items can be consumed only once.
pub fn Value.make_one_shot_iterator(items []Value) Value {
	return Value.from_object(&OneShotIterator{
		state: &OneShotState{
			items: items
		}
	})
}

// MergedMap merges multiple map-like values; later values win.
struct MergedMap {
	ObjectBase
	sources []Value
}

fn (m &MergedMap) object_repr() ObjectRepr {
	return .map_
}

fn (m &MergedMap) keys() ?[]string {
	mut seen := map[string]bool{}
	for src in m.sources {
		if mm := src.as_map() {
			for k, _ in mm {
				seen[k] = true
			}
		} else if o := src.obj {
			if ks := o.keys() {
				for k in ks {
					seen[k] = true
				}
			}
		}
	}
	mut keys := seen.keys()
	keys.sort()
	return keys
}

fn (m &MergedMap) get_attr(name string) Value {
	for i := m.sources.len - 1; i >= 0; i-- {
		v := m.sources[i].get_attr(name)
		if !v.is_undefined() {
			return v
		}
	}
	return Value.undefined()
}

fn (m &MergedMap) to_map() ?map[string]Value {
	mut result := map[string]Value{}
	for k in m.keys() or { []string{} } {
		result[k] = m.get_attr(k)
	}
	return result
}

fn (m &MergedMap) to_str() string {
	return value_format_map(m.to_map() or { map[string]Value{} }, true)
}

// Value.merge_maps combines map-like values into one lazy map; later values win.
pub fn Value.merge_maps(sources []Value) Value {
	if sources.len == 1 {
		return sources[0]
	}
	return Value.from_object(&MergedMap{
		sources: sources
	})
}
