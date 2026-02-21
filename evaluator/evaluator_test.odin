#+feature dynamic-literals
package evaluator

import "core:bytes"
import "core:fmt"
import "core:mem"
import "core:testing"

import "../ast"
import "../lexer"
import "../object"
import "../parser"

Types1 :: union {
	i64,
}

Types2 :: union #no_nil {
	i64,
	string,
}

Types3 :: union #no_nil {
	i64,
	[4]i64,
}

test_eval :: proc(input: string) -> ^object.Object {
	l := lexer.new_lexer(input)
	defer lexer.delete_lexer(l)

	p := parser.new_parser(l)
	defer parser.delete_parser(p)

	program := parser.parse_program(p)
	defer ast.delete_program(program)

	env := object.new_enviroment()
	defer object.delete_enviroment(env)

	return eval(program, env)
}

test_integer_object :: proc(t: ^testing.T, obj: ^object.Object, expected: i64) -> bool {
	result, ok := obj.derived.(^object.Integer)
	if !ok {
		testing.expectf(t, true, "object is not Integer. got=%T (%v)", obj, obj.derived)
		return false
	}
	if result.value != expected {
		testing.expectf(t, true, "object has wrong value. got=%d, want=%d", result.value, expected)
		return false
	}
	return true
}

test_boolean_object :: proc(t: ^testing.T, obj: ^object.Object, expected: bool) -> bool {
	result, ok := obj.derived.(^object.Boolean)
	if !ok {
		testing.expectf(t, true, "object is not Boolean. got=%T (%v)", obj, obj.derived)
		return false
	}
	if result.value != expected {
		testing.expectf(t, true, "object has wrong value. got=%t, want=%t", result.value, expected)
		return false
	}
	return true
}

test_null_object :: proc(t: ^testing.T, obj: ^object.Object) -> bool {
	if obj != NULL {
		testing.expectf(t, true, "object is not NULL. got=%T (%v)", obj, obj.derived)
		return false
	}
	return true
}

// tests

test_eval_integer_expr :: proc(t: ^testing.T) {
	tests := []struct {
		input:    string,
		expected: i64,
	} {
		{"5", 5},
		{"10", 10},
		{"-5", -5},
		{"-10", -10},
		{"5 + 5 + 5 + 5 - 10", 10},
		{"2 * 2 * 2 * 2 * 2", 32},
		{"-50 + 100 + -50", 0},
		{"5 * 2 + 10", 20},
		{"5 + 2 * 10", 25},
		{"20 + 2 * -10", 0},
		{"50 / 2 * 2 + 10", 60},
		{"2 * (5 + 10)", 30},
		{"3 * 3 * 3 + 10", 37},
		{"3 * (3 * 3) + 10", 37},
		{"(5 + 10 * 2 + 15 / 3) * 2 + -10", 50},
	}

	for tt in tests {
		evaluated := test_eval(tt.input)
		test_integer_object(t, evaluated, tt.expected)
	}
}

test_eval_boolean_expr :: proc(t: ^testing.T) {
	tests := []struct {
		input:    string,
		expected: bool,
	} {
		{"true", true},
		{"false", false},
		{"1 < 2", true},
		{"1 > 2", false},
		{"1 < 1", false},
		{"1 > 1", false},
		{"1 == 1", true},
		{"1 != 1", false},
		{"1 == 2", false},
		{"1 != 2", true},
		{"true == true", true},
		{"false == false", true},
		{"true == false", false},
		{"true != false", true},
		{"false != true", true},
		{"(1 < 2) == true", true},
		{"(1 < 2) == false", false},
		{"(1 > 2) == true", false},
		{"(1 > 2) == false", true},
	}

	for tt in tests {
		evaluated := test_eval(tt.input)
		test_boolean_object(t, evaluated, tt.expected)
	}
}


test_bang_operator :: proc(t: ^testing.T) {
	tests := []struct {
		input:    string,
		expected: bool,
	} {
		{"!true", false},
		{"!false", true},
		{"!5", false},
		{"!!true", true},
		{"!!false", false},
		{"!!5", true},
	}

	for tt in tests {
		evaluated := test_eval(tt.input)
		test_boolean_object(t, evaluated, tt.expected)
	}
}

test_if_else_expr :: proc(t: ^testing.T) {
	tests := []struct {
		input:    string,
		expected: Types1,
	} {
		{"if (true) { 10 }", 10},
		{"if (false) { 10 }", nil},
		{"if (1) { 10 }", 10},
		{"if (1 < 2) { 10 }", 10},
		{"if (1 > 2) { 10 }", nil},
		{"if (1 > 2) { 10 } else { 20 }", 20},
		{"if (1 < 2) { 10 } else { 20 }", 10},
	}
	for tt in tests {
		evaluated := test_eval(tt.input)
		switch e in tt.expected {
		case i64:
			test_integer_object(t, evaluated, tt.expected.(i64))
		case:
			test_null_object(t, evaluated)
		}
	}
}

test_return_stmts :: proc(t: ^testing.T) {
	tests := []struct {
		input:    string,
		expected: i64,
	} {
		{"return 10;", 10},
		{"return 10; 9;", 10},
		{"return 2 * 5; 9;", 10},
		{"9; return 2 * 5; 9;", 10},
		{`
		if (10 > 1) {
		  if (10 > 1) {
		    return 10;
		  }

		  return 1;
		}
		`, 10},
	}

	for tt in tests {
		evaluated := test_eval(tt.input)
		test_integer_object(t, evaluated, tt.expected)
	}
}

test_error_handling :: proc(t: ^testing.T) {
	tests := []struct {
		input:        string,
		expected_msg: string,
	} {
		{"5 + true;", "type mismatch: INTEGER + BOOLEAN"},
		{"5 + true; 5;", "type mismatch: INTEGER + BOOLEAN"},
		{"-true", "unknown operator: -BOOLEAN"},
		{"true + false;", "unknown operator: BOOLEAN + BOOLEAN"},
		{"5; true + false; 5", "unknown operator: BOOLEAN + BOOLEAN"},
		{"if (10 > 1) { true + false; }", "unknown operator: BOOLEAN + BOOLEAN"},
		{
			`
		if (10 > 1) {
		  if (10 > 1) {
		    return true + false;
		  }

		  return 1;
		}
		`,
			"unknown operator: BOOLEAN + BOOLEAN",
		},
		{"foobar", "identifier not found: foobar"},
		{`"Hello" - "World"`, "unknown operator: STRING - STRING"},
		{`{"name": "Monkey"}[fn(x) { x }];`, "unusable as hash key: FUNCTION"},
	}

	for tt in tests {
		evaluated := test_eval(tt.input)

		err_obj, ok := evaluated.derived.(^object.Error)
		if !ok {
			testing.expectf(
				t,
				true,
				"no error object returned. got=%T (%v)",
				evaluated,
				evaluated.derived,
			)
			continue
		}

		if err_obj.message != tt.expected_msg {
			testing.expectf(
				t,
				true,
				"wrong error message. expected=%q, got=%q",
				tt.expected_msg,
				err_obj.message,
			)
		}
	}
}

test_let_stmts :: proc(t: ^testing.T) {
	tests := []struct {
		input:    string,
		expected: i64,
	} {
		{"let a = 5; a;", 5},
		{"let a = 5 * 6; a;", 30},
		{"let a = 5; let b = a; b;", 5},
		{"let a = 5; let b = a; let c = a + b + 5; c;", 15},
		{"let a = 9; let b = 1; let c = a + b; a; b; c;", 10},
		{"let d = if (10 > 5) { 99 } else { 100 }; d;", 99},
	}

	for tt in tests {
		evaluated := test_eval(tt.input)
		test_integer_object(t, evaluated, tt.expected)
	}
}

test_function_object :: proc(t: ^testing.T) {
	input := "fn(x) { x + 2; };"

	l := lexer.new_lexer(input)
	defer lexer.delete_lexer(l)

	p := parser.new_parser(l)
	defer parser.delete_parser(p)

	program := parser.parse_program(p)
	defer ast.delete_program(program)

	env := object.new_enviroment()
	defer object.delete_enviroment(env)

	evaluated := eval(program, env)
	fn, ok := evaluated.derived.(^object.Function)
	if !ok {
		fmt.panicf("object is not Function. got=%T (%v)", evaluated, evaluated.derived)
	}

	if len(fn.parameters) != 1 {
		fmt.panicf("function has wrong parameters. Parameters=%v", fn.parameters)
	}

	{
		buf := ast.to_string(fn.parameters[0])
		defer bytes.buffer_destroy(&buf)
		actual := bytes.buffer_to_string(&buf)
		if actual != "x" {
			fmt.panicf("parameter is not 'x'. got=%v", fn.parameters[0])
		}
	}

	expected_body := "(x + 2)"

	{
		buf := ast.to_string(fn.body)
		defer bytes.buffer_destroy(&buf)
		actual := bytes.buffer_to_string(&buf)
		if actual != expected_body {
			fmt.panicf("body is not %q. got=%q", expected_body, actual)
		}
	}
}

test_function_application :: proc(t: ^testing.T) {
	tests := []struct {
		input:    string,
		expected: i64,
	} {
		{"let identity = fn(x) { x; }; identity(5);", 5},
		{"let identity = fn(x) { return x; }; identity(5);", 5},
		{"let double = fn(x) { x * 2; }; double(5);", 10},
		{"let add = fn(x, y) { x + y; }; add(5, 5);", 10},
		{"let add = fn(x, y) { x + y; }; add(5 + 5, add(5, 5));", 20},
		{"fn(x) { x; }(5)", 5},
	}

	for tt in tests {

		l := lexer.new_lexer(tt.input)
		defer lexer.delete_lexer(l)

		p := parser.new_parser(l)
		defer parser.delete_parser(p)

		program := parser.parse_program(p)
		defer ast.delete_program(program)

		env := object.new_enviroment()
		defer object.delete_enviroment(env)

		evaluated := eval(program, env)
		test_integer_object(t, evaluated, tt.expected)
	}
}

test_string_literal :: proc(t: ^testing.T) {
	input := `"Hello World!"`

	evaluated := test_eval(input)
	str, ok := evaluated.derived.(^object.String)
	if !ok {
		fmt.panicf("object is not String. got=%T (%v)", evaluated, evaluated.derived)
	}

	if str.value != "Hello World!" {
		fmt.panicf("String has wrong value. got=%q", str.value)
	}
}

test_string_concatenation :: proc(t: ^testing.T) {
	input := `"Hello" + " " + "World!"`

	evaluated := test_eval(input)
	str, ok := evaluated.derived.(^object.String)
	if !ok {
		fmt.panicf("object is not String. got=%T (%v)", evaluated, evaluated.derived)
	}

	if str.value != "Hello World!" {
		fmt.panicf("String has wrong value. got=%q", str.value)
	}
}

test_string_complex_cases :: proc(t: ^testing.T) {

	tests := []struct {
		input:    string,
		expected: string,
	} {
		{
			`
            let a = "A";
            let b = "B";
            let space = " ";
            let concat = fn(a, b){ a + space + b };
            concat(a, b);
		`,
			"A B",
		},
		{
			`
            let makeGreeter = fn(greeting) { fn(name) { greeting + " " + name + "!" } };
            let hello = makeGreeter("Hello");
            hello("Thorsten");
    `,
			"Hello Thorsten!",
		},
	}

	for tt in tests {

		evaluated := test_eval(tt.input)
		str, ok := evaluated.derived.(^object.String)
		if !ok {
			fmt.panicf("object is not String. got=%T (%v)", evaluated, evaluated.derived)
		}

		if str.value != tt.expected {
			fmt.panicf("String has wrong value. got=%q", str.value)
		}
	}
}

test_builtin_functions :: proc(t: ^testing.T) {
	tests := []struct {
		input:    string,
		expected: Types2,
	} {
		{`len("")`, 0},
		{`len("four")`, 4},
		{`len("hello world")`, 11},
		{`len(1)`, "argument to `len` not supported, got INTEGER"},
		{`len("one", "two")`, "wrong number of arguments. got=2, want=1"},
	}

	for tt in tests {
		evaluated := test_eval(tt.input)

		switch expected in tt.expected {
		case i64:
			test_integer_object(t, evaluated, expected)
		case string:
			err_obj, ok := evaluated.derived.(^object.Error)
			if !ok {
				testing.expectf(
					t,
					true,
					"object is not Error. got=%T (%v)",
					evaluated,
					evaluated.derived,
				)
			}
			if err_obj.message != expected {
				testing.expectf(
					t,
					true,
					"wrong error message. expected=%q, got=%q",
					expected,
					err_obj.message,
				)
			}

		}
	}
}

test_array_literals :: proc(t: ^testing.T) {
	input := "[1, 2 * 2, 3 + 3]"

	evaluated := test_eval(input)
	result, ok := evaluated.derived.(^object.Array)
	if !ok {
		fmt.panicf("object is not Array. got=%T (%v)", evaluated, evaluated.derived)
	}

	if len(result.elements) != 3 {
		fmt.panicf("array has wrong num of elements. got=%d", len(result.elements))
	}
	test_integer_object(t, result.elements[0], 1)
	test_integer_object(t, result.elements[1], 4)
	test_integer_object(t, result.elements[2], 6)
}

test_array_index_exprs :: proc(t: ^testing.T) {
	tests := []struct {
		input:    string,
		expected: Types1,
	} {
		{"[1, 2, 3][0]", 1},
		{"[1, 2, 3][1]", 2},
		{"[1, 2, 3][2]", 3},
		{"let i = 0; [1][i];", 1},
		{"[1, 2, 3][1 + 1];", 3},
		{"let myArray = [1, 2, 3]; myArray[2];", 3},
		{"let myArray = [1, 2, 3]; myArray[0] + myArray[1] + myArray[2];", 6},
		{"let myArray = [1, 2, 3]; let i = myArray[0]; myArray[i]", 2},
		{"[1, 2, 3][3]", nil},
		{"[1, 2, 3][-1]", nil},
	}

	for tt in tests {
		evaluated := test_eval(tt.input)
		switch e in tt.expected {
		case i64:
			test_integer_object(t, evaluated, tt.expected.(i64))
		case:
			test_null_object(t, evaluated)
		}
	}
}

test_array_complex_cases :: proc(t: ^testing.T) {
	tests := []struct {
		input:    string,
		expected: Types3,
	} {
		{
			`
            let map = fn(arr, f) {
                let iter = fn(arr, accumulated) {
                    if (len(arr) == 0) {
                        accumulated
                    } else {
                        iter(rest(arr), push(accumulated, f(first(arr))));
                    }
                };

                iter(arr, []);
            };
            let a = [1, 2, 3, 4];
            let double = fn(x) { x * 2 };
            map(a, double);
        `,
			[4]i64{2, 4, 6, 8},
		},
		{
			`
            let reduce = fn(arr, initial, f) {
                let iter = fn(arr, result) {
                    if (len(arr) == 0) {
                        result
                    } else {
                        iter(rest(arr), f(result, first(arr)));
                    }
                };

                iter(arr, initial);
            };
            let sum = fn(arr) {
                reduce(arr, 0, fn(initial, el) { initial + el });
            };
            sum([1, 2, 3, 4, 5]);
            `,
			15,
		},
	}

	for tt in tests {
		evaluated := test_eval(tt.input)
		switch e in tt.expected {
		case i64:
			test_integer_object(t, evaluated, tt.expected.(i64))
		case [4]i64:
			for i in 0 ..< 4 {
				test_integer_object(
					t,
					evaluated.derived.(^object.Array).elements[i],
					tt.expected.([4]i64)[i],
				)
			}
		}
	}
}

test_string_hash_key :: proc(t: ^testing.T) {
	// hello1
	hello1 := object.new_object(object.String)
	hello1.value = "Hello World"
	// hello2
	hello2 := object.new_object(object.String)
	hello2.value = "Hello World"
	// diff1
	diff1 := object.new_object(object.String)
	diff1.value = "My name is johnny"
	// diff2
	diff2 := object.new_object(object.String)
	diff2.value = "My name is johnny"

	if object.hash_key(hello1) != object.hash_key(hello2) {
		testing.expectf(t, true, "strings with same content have different hash keys")
	}
	if object.hash_key(diff1) != object.hash_key(diff2) {
		testing.expectf(t, true, "strings with same content have different hash keys")
	}
	if object.hash_key(hello1) == object.hash_key(diff1) {
		testing.expectf(t, true, "strings with different content have same hash keys")
	}
}

test_hash_literals :: proc(t: ^testing.T) {
	input := `
	let two = "two";
	{
	    "one": 10 - 9,
	    two: 1 + 1,
	    "thr" + "ee": 6 / 2,
	    4: 4,
	    true: 5,
	    false: 6
	}
	`

	evaluated := test_eval(input)
	result, ok := evaluated.derived.(^object.Hash)
	if !ok {
		fmt.panicf("eval didn't return Hash. got=%T (%v)", evaluated, evaluated.derived)
	}

	v1 := object.new_object(object.String)
	v1.value = "one"
	vk1 := object.hash_key(v1)

	v2 := object.new_object(object.String)
	v2.value = "two"
	vk2 := object.hash_key(v2)


	v3 := object.new_object(object.String)
	v3.value = "three"
	vk3 := object.hash_key(v3)

	v4 := object.new_object(object.Integer)
	v4.value = 4
	vk4 := object.hash_key(v4)

	v5 := TRUE
	vk5 := object.hash_key(v5)

	v6 := FALSE
	vk6 := object.hash_key(v6)

	expected := map[object.Hash_Key]i64 {
		vk1 = 1,
		vk2 = 2,
		vk3 = 3,
		vk4 = 4,
		vk5 = 5,
		vk6 = 6,
	}
	defer delete(expected)

	if len(result.pairs) != len(expected) {
		fmt.panicf("Hash has wrong num of pairs. got=%d", len(result.pairs))
	}

	for expected_key, expected_value in expected {
		pair, ok := result.pairs[expected_key]
		if !ok {
			testing.expectf(t, true, "no pair for given key in Pairs")
		}

		test_integer_object(t, pair.value, expected_value)
	}
}

test_hash_index_exprs :: proc(t: ^testing.T) {
	tests := []struct {
		input:    string,
		expected: Types1,
	} {
		{`{"foo": 5}["foo"]`, 5},
		{`{"foo": 5}["bar"]`, nil},
		{`let key = "foo"; {"foo": 5}[key]`, 5},
		{`{}["foo"]`, nil},
		{`{5: 5}[5]`, 5},
		{`{true: 5}[true]`, 5},
		{`{false: 5}[false]`, 5},
	}

	for tt in tests {
		evaluated := test_eval(tt.input)
		integer, ok := tt.expected.(i64)
		if ok {
			test_integer_object(t, evaluated, i64(integer))
		} else {
			test_null_object(t, evaluated)
		}
	}
}

run_test :: proc(t: ^testing.T, msg: string, func: proc(t: ^testing.T)) {
	fmt.println(msg)
	func(t)
}

@(test)
test_evaluator_main :: proc(t: ^testing.T) {

	when ODIN_DEBUG {
		track: mem.Tracking_Allocator
		mem.tracking_allocator_init(&track, context.allocator)
		context.allocator = mem.tracking_allocator(&track)

		defer {
			if len(track.allocation_map) > 0 {
				fmt.eprintf("=== %v allocations not freed: ===\n", len(track.allocation_map))
				for _, entry in track.allocation_map {
					fmt.eprintf("- %v bytes @ %v\n", entry.size, entry.location)
					fmt.eprintf("%p\n", entry.memory)
				}
			}
			if len(track.bad_free_array) > 0 {
				fmt.eprintf("=== %v incorrect frees: ===\n", len(track.bad_free_array))
				for entry in track.bad_free_array {
					fmt.eprintf("- %p @ %v\n", entry.memory, entry.location)
				}
			}
			mem.tracking_allocator_destroy(&track)
		}
	}

	new_eval()
	defer delete_eval()

	run_test(t, "[RUN] test_eval_integer_expr", test_eval_integer_expr)
	run_test(t, "[RUN] test_eval_boolean_expr", test_eval_boolean_expr)
	run_test(t, "[RUN] test_bang_operator", test_bang_operator)
	run_test(t, "[RUN] test_if_else_expr", test_if_else_expr)
	run_test(t, "[RUN] test_return_stmts", test_return_stmts)
	run_test(t, "[RUN] test_error_handling", test_error_handling)
	run_test(t, "[RUN] test_let_stmts", test_let_stmts)
	run_test(t, "[RUN] test_function_object", test_function_object)
	run_test(t, "[RUN] test_function_application", test_function_application)
	run_test(t, "[RUN] test_string_literal", test_string_literal)
	run_test(t, "[RUN] test_string_concatenation", test_string_concatenation)
	run_test(t, "[RUN] test_string_complex_cases", test_string_complex_cases)
	run_test(t, "[RUN] test_builtin_functions", test_builtin_functions)
	run_test(t, "[RUN] test_array_literals", test_array_literals)
	run_test(t, "[RUN] test_array_index_exprs", test_array_index_exprs)
	run_test(t, "[RUN] test_array_complex_cases", test_array_complex_cases)
	run_test(t, "[RUN] test_string_hash_key", test_string_hash_key)
	run_test(t, "[RUN] test_hash_literals", test_hash_literals)
	run_test(t, "[RUN] test_hash_index_exprs", test_hash_index_exprs)
}
