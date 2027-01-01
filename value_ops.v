module j2

import math
import math.big

const max_repeated_string_len = 100_000_000
const max_repeated_sequence_len = 100_000_000
const min_i128_as_u128 = '170141183460469231731687303715884105728'

pub fn (v Value) neg() !Value {
	if v.kind == .number && v.obj == none {
		if v.big_value.len > 0 {
			if v.big_value == min_i128_as_u128 {
				return v
			}
			if v.big_value.starts_with('-') {
				return Value.from_big_int(v.big_value[1..])
			}
			return Value.from_big_int('-' + v.big_value)
		}
		if v.is_float {
			return Value.from_float(-v.float_value)
		}
		return Value.from_int(-v.int_value)
	}
	return error('cannot negate ${v.kind}')
}

fn value_as_arithmetic_float(v Value) ?f64 {
	if b := v.as_bool() {
		return if b { 1.0 } else { 0.0 }
	}
	return v.as_float()
}

fn value_is_arithmetic_int(v Value) bool {
	return v.is_actual_int() || v.kind == .bool_
}

fn value_arithmetic_int(v Value) i64 {
	if v.kind == .bool_ {
		return if v.bool_value { 1 } else { 0 }
	}
	return v.int_value
}

pub fn (v Value) add(other Value) !Value {
	if s1 := v.as_string() {
		if s2 := other.as_string() {
			if v.is_safe() || other.is_safe() {
				return Value.from_safe_string(s1 + s2)
			}
			return Value.from_string(s1 + s2)
		}
	}
	if f1 := value_as_arithmetic_float(v) {
		if f2 := value_as_arithmetic_float(other) {
			if value_is_arithmetic_int(v) && value_is_arithmetic_int(other) {
				return Value.from_int(value_arithmetic_int(v) + value_arithmetic_int(other))
			}
			return Value.from_float(f1 + f2)
		}
	}
	if v.is_tuple() || other.is_tuple() {
		if v.is_tuple() && other.is_tuple() {
			mut result := v.seq_value.clone()
			result << other.seq_value
			return Value.from_tuple(result)
		}
		return error('cannot add ${v.kind} and ${other.kind}')
	}
	if s1 := v.as_slice() {
		if s2 := other.as_slice() {
			mut result := s1.clone()
			result << s2
			return Value.from_seq(result)
		}
	}
	return error('cannot add ${v.kind} and ${other.kind}')
}

pub fn (v Value) sub(other Value) !Value {
	if f1 := v.as_float() {
		if f2 := other.as_float() {
			if v.is_actual_int() && other.is_actual_int() {
				return Value.from_int(v.int_value - other.int_value)
			}
			return Value.from_float(f1 - f2)
		}
	}
	return error('cannot subtract ${other.kind} from ${v.kind}')
}

fn value_repeat_string(s string, n i64, safe bool) !Value {
	if n < 0 {
		return error('strings can only be multiplied with integers')
	}
	if s.len > 0 && n > i64(max_repeated_string_len / s.len) {
		return error('repeated string is too large')
	}
	repeated := if s.len > 0 { s.repeat(int(n)) } else { '' }
	return if safe { Value.from_safe_string(repeated) } else { Value.from_string(repeated) }
}

pub fn (v Value) mul(other Value) !Value {
	if s := v.as_string() {
		if n := other.as_int() {
			if n >= 0 {
				return value_repeat_string(s, n, v.is_safe())
			}
		}
	}
	if n := v.as_int() {
		if n >= 0 {
			if s := other.as_string() {
				return value_repeat_string(s, n, other.is_safe())
			}
		}
	}
	if n := other.as_int() {
		if v.kind == .seq || v.kind == .iterable {
			return value_repeat_iterable(v, n)
		}
	}
	if n := v.as_int() {
		if other.kind == .seq || other.kind == .iterable {
			return value_repeat_iterable(other, n)
		}
	}
	if f1 := v.as_float() {
		if f2 := other.as_float() {
			if v.is_actual_int() && other.is_actual_int() {
				return Value.from_int(v.int_value * other.int_value)
			}
			return Value.from_float(f1 * f2)
		}
	}
	return error('cannot multiply ${v.kind} and ${other.kind}')
}

fn value_repeat_iterable(seq Value, n i64) !Value {
	if n < 0 {
		return error('sequences and iterables can only be multiplied with integers')
	}
	length := seq.len() or { return error('cannot repeat unsized iterables') }
	if length == 0 || n == 0 {
		return if seq.is_tuple() { Value.from_tuple([]Value{}) } else { Value.from_seq([]Value{}) }
	}
	if n > i64(max_repeated_sequence_len / length) {
		return error('repeated sequence is too large')
	}
	items := seq.iter() or { return error('cannot repeat unsized iterables') }
	mut result := []Value{cap: length * int(n)}
	for _ in 0 .. n {
		result << items
	}
	return if seq.is_tuple() { Value.from_tuple(result) } else { Value.from_seq(result) }
}

pub fn (v Value) div(other Value) !Value {
	if f1 := v.as_float() {
		if f2 := other.as_float() {
			if f2 == 0 {
				return error('division by zero')
			}
			return Value.from_float(f1 / f2)
		}
	}
	return error('cannot divide ${v.kind} by ${other.kind}')
}

fn value_int_div_rem_floor(a i64, b i64) (i64, i64) {
	mut quotient := a / b
	mut remainder := a % b
	if remainder != 0 && (remainder < 0) != (b < 0) {
		quotient--
		remainder += b
	}
	return quotient, remainder
}

fn value_float_div_rem_floor(a f64, b f64) (f64, f64) {
	mut remainder := math.mod(a, b)
	mut quotient := (a - remainder) / b
	if remainder != 0 {
		if (remainder < 0) != (b < 0) {
			remainder += b
			quotient--
		}
	} else {
		remainder = math.copysign(0, b)
	}
	if quotient != 0 {
		mut floored := math.floor(quotient)
		if quotient - floored > 0.5 {
			floored++
		}
		quotient = floored
	} else {
		quotient = math.copysign(0, a / b)
	}
	return quotient, remainder
}

pub fn (v Value) floor_div(other Value) !Value {
	if v.is_actual_int() && other.is_actual_int() {
		i1 := v.int_value
		i2 := other.int_value
		if i2 == 0 {
			return error('division by zero')
		}
		if i1 == min_i64 && i2 == -1 {
			return Value.from_big_int(big.integer_from_i64(i1).neg().str())
		}
		q, _ := value_int_div_rem_floor(i1, i2)
		return Value.from_int(q)
	}
	if f1 := v.as_float() {
		if f2 := other.as_float() {
			if f2 == 0 {
				return error('division by zero')
			}
			q, _ := value_float_div_rem_floor(f1, f2)
			return Value.from_float(q)
		}
	}
	return error('cannot floor divide ${v.kind} by ${other.kind}')
}

pub fn (v Value) rem(other Value) !Value {
	if v.is_actual_int() && other.is_actual_int() {
		if other.int_value == 0 {
			return error('modulo by zero')
		}
		if other.int_value == -1 {
			return Value.from_int(0)
		}
		_, r := value_int_div_rem_floor(v.int_value, other.int_value)
		return Value.from_int(r)
	}
	if f1 := v.as_float() {
		if f2 := other.as_float() {
			if f2 == 0 {
				return error('modulo by zero')
			}
			_, r := value_float_div_rem_floor(f1, f2)
			return Value.from_float(r)
		}
	}
	return error('cannot modulo ${v.kind} by ${other.kind}')
}

pub fn (v Value) pow(other Value) !Value {
	if f1 := v.as_float() {
		if f2 := other.as_float() {
			result := math.pow(f1, f2)
			if _ := v.as_int() {
				if i2 := other.as_int() {
					if i2 >= 0 && result == math.trunc(result) && result <= 9.223372036854775807e18
						&& result >= -9.223372036854775808e18 {
						return Value.from_int(i64(result))
					}
				}
			}
			return Value.from_float(result)
		}
	}
	return error('cannot compute power of ${v.kind} and ${other.kind}')
}

fn value_bool_to_float(b bool) f64 {
	return if b { 1.0 } else { 0.0 }
}

pub fn (v Value) equal(other Value) bool {
	if v.is_undefined() || other.is_undefined() {
		return v.is_undefined() && other.is_undefined()
	}
	if v.is_none() || other.is_none() {
		return v.is_none() && other.is_none()
	}
	if b1 := v.as_bool() {
		if b2 := other.as_bool() {
			return b1 == b2
		}
		if f2 := other.as_float() {
			return value_bool_to_float(b1) == f2
		}
		return false
	}
	if f1 := v.as_float() {
		if b2 := other.as_bool() {
			return f1 == value_bool_to_float(b2)
		}
		if f2 := other.as_float() {
			if v.is_actual_int() && other.is_actual_int() {
				return v.int_value == other.int_value
			}
			return f1 == f2
		}
		return false
	}
	if v.is_big_int() || other.is_big_int() {
		return v.big_value == other.big_value
	}
	if s1 := v.as_string() {
		if s2 := other.as_string() {
			return s1 == s2
		}
		return false
	}
	if seq1 := v.as_slice() {
		if seq2 := other.as_slice() {
			if v.is_tuple() != other.is_tuple() || seq1.len != seq2.len {
				return false
			}
			for i, item in seq1 {
				if !item.equal(seq2[i]) {
					return false
				}
			}
			return true
		}
		return false
	}
	if m1 := v.as_map() {
		if m2 := other.as_map() {
			if m1.len != m2.len {
				return false
			}
			for k, val1 in m1 {
				val2 := m2[k] or { return false }
				if !val1.equal(val2) {
					return false
				}
			}
			return true
		}
		return false
	}
	return false
}

fn value_kind_order(k ValueKind) int {
	return match k {
		.undefined { 0 }
		.none { 1 }
		.bool_ { 2 }
		.number { 3 }
		.string_ { 4 }
		.bytes_ { 5 }
		.seq { 6 }
		.map_ { 7 }
		else { 8 }
	}
}

fn value_cmp_ord[T](a T, b T) int {
	if a < b {
		return -1
	}
	if a > b {
		return 1
	}
	return 0
}

// compare orders values by kind first and then by value; none means incomparable.
pub fn (v Value) compare(other Value) ?int {
	k1 := value_kind_order(v.kind)
	k2 := value_kind_order(other.kind)
	if k1 != k2 {
		return value_cmp_ord(k1, k2)
	}
	if b1 := v.as_bool() {
		if b2 := other.as_bool() {
			return value_cmp_ord(int(b1), int(b2))
		}
	}
	if v.is_actual_int() && other.is_actual_int() {
		return value_cmp_ord(v.int_value, other.int_value)
	}
	if f1 := v.as_float() {
		if f2 := other.as_float() {
			return value_cmp_ord(f1, f2)
		}
	}
	if s1 := v.as_string() {
		if s2 := other.as_string() {
			return value_cmp_ord(s1, s2)
		}
	}
	if seq1 := v.as_slice() {
		if seq2 := other.as_slice() {
			if v.is_tuple() != other.is_tuple() {
				return if v.is_tuple() { 1 } else { -1 }
			}
			min_len := if seq1.len < seq2.len { seq1.len } else { seq2.len }
			for i in 0 .. min_len {
				if c := seq1[i].compare(seq2[i]) {
					if c != 0 {
						return c
					}
				}
			}
			return value_cmp_ord(seq1.len, seq2.len)
		}
	}
	if o1 := v.obj {
		if o2 := other.obj {
			return o1.compare_to(o2)
		}
	}
	return none
}

pub fn (v Value) contains(other Value) bool {
	if v.obj != none {
		return false
	}
	match v.kind {
		.string_ {
			if s := other.as_string() {
				return v.string_value.contains(s)
			}
		}
		.seq {
			for item in v.seq_value {
				if item.equal(other) {
					return true
				}
			}
		}
		.map_ {
			if s := other.as_string() {
				return s in v.map_value
			}
		}
		else {}
	}
	return false
}

// concat implements the `~` operator.
pub fn (v Value) concat(other Value) Value {
	combined := v.str() + other.str()
	if v.is_safe() && other.is_safe() {
		return Value.from_safe_string(combined)
	}
	return Value.from_string(combined)
}
