extends Node
# Small Lua subset interpreter
class Scope:
	var v = {}
	var up
	func _init(u = null):
		up = u
	func find(n):
		var s = self
		while s:
			if s.v.has(n):
				return s
			s = s.up
		return null
class Table:
	var d = {}
class Fn:
	var params
	var body
	var env
class Native:
	var id
	func _init(i):
		id = i

const PREC = {"or":1,"and":2,"<":3,">":3,"<=":3,">=":3,"==":3,"~=":3,"..":4,"+":5,"-":5,"*":6,"/":6,"%":6,"^":8}
var host
var toks = []
var p = 0
var err = ""
var steps = 0
var depth = 0
var G = Scope.new()

func fail(m):
	if err == "":
		err = m
		host.log_line("Error: " + m)

func lex(src):
	var re = RegEx.new()
	re.compile("--\\[\\[[\\s\\S]*?\\]\\]|--[^\\n]*|\"(?:\\\\.|[^\"\\\\\\n])*\"|'(?:\\\\.|[^'\\\\\\n])*'|\\d+(?:\\.(?!\\.)\\d*)?|\\.\\d+|[A-Za-z_]\\w*|\\.\\.|==|~=|<=|>=|\\+=|-=|\\*=|/=|\\S")
	for m in re.search_all(src):
		var s = m.get_string()
		if s.begins_with("--"):
			continue
		var k = "op"
		if s[0] == "\"" or s[0] == "'":
			k = "str"
			s = s.substr(1, s.length() - 2).c_unescape()
		elif (s[0] >= "0" and s[0] <= "9") or (s[0] == "." and s.length() > 1 and s[1] >= "0" and s[1] <= "9"):
			k = "num"
		elif s.is_valid_identifier():
			k = "name"
		toks.append([k, s])
	toks.append(["eof", "<end>"])

func peek():
	return toks[p][1] if toks[p][0] != "str" else ""
func next():
	var t = toks[p]
	if p < toks.size() - 1:
		p += 1
	return t
func accept(s):
	if peek() == s:
		next()
		return true
	return false
func expect(s):
	if not accept(s):
		fail("expected '%s' near '%s'" % [s, toks[p][1]])
func ident():
	if toks[p][0] != "name":
		fail("name expected near '%s'" % toks[p][1])
	return next()[1]

func block():
	var out = []
	while err == "" and toks[p][0] != "eof" and not peek() in ["end", "else", "elseif", "until"]:
		if not accept(";"):
			out.append(statement())
	return out
func explist():
	var out = [expr()]
	while accept(","):
		out.append(expr())
	return out
func body():
	expect("(")
	var params = []
	while err == "" and not accept(")"):
		params.append(ident())
		accept(",")
	var b = block()
	expect("end")
	return ["fn", params, b]

func statement():
	if accept("local"):
		if accept("function"):
			var n = ident()
			return ["localfn", n, body()]
		var names = [ident()]
		while accept(","):
			names.append(ident())
		return ["local", names, explist() if accept("=") else []]
	if accept("function"):
		var t = ["name", ident()]
		while accept("."):
			t = ["index", t, ["str", ident()]]
		var is_method = accept(":")
		if is_method:
			t = ["index", t, ["str", ident()]]
		var f = body()
		if is_method:
			f[1].push_front("self")
		return ["assign", [t], [f]]
	if accept("if"):
		var cases = []
		var other = []
		while true:
			var c = expr()
			expect("then")
			cases.append([c, block()])
			if not accept("elseif"):
				break
		if accept("else"):
			other = block()
		expect("end")
		return ["if", cases, other]
	if accept("while"):
		var c = expr()
		expect("do")
		var b = block()
		expect("end")
		return ["while", c, b]
	if accept("repeat"):
		var b = block()
		expect("until")
		return ["repeat", b, expr()]
	if accept("for"):
		var names = [ident()]
		if accept("="):
			var a = expr()
			expect(",")
			var z = expr()
			var s = expr() if accept(",") else ["lit", 1.0]
			expect("do")
			var b = block()
			expect("end")
			return ["fornum", names[0], a, z, s, b]
		while accept(","):
			names.append(ident())
		expect("in")
		var e = expr()
		expect("do")
		var b2 = block()
		expect("end")
		return ["forin", names, e, b2]
	if accept("do"):
		var b = block()
		expect("end")
		return ["do", b]
	if accept("return"):
		return ["ret", [] if peek() in ["end", "else", "elseif", "until", "<end>", ";"] else explist()]
	if accept("break"):
		return ["break"]
	var first = suffixed()
	if peek() in ["+=", "-=", "*=", "/="]:
		var op = next()[1].left(1)
		return ["compound", first, op, expr()]
	if peek() in ["=", ","]:
		var targets = [first]
		while accept(","):
			targets.append(suffixed())
		expect("=")
		return ["assign", targets, explist()]
	if not first[0] in ["call", "method"]:
		fail("syntax error near '%s'" % toks[p][1])
	return ["callstat", first]

func suffixed():
	var e
	if accept("("):
		e = ["paren", expr()]
		expect(")")
	else:
		e = ["name", ident()]
	while err == "":
		if accept("."):
			e = ["index", e, ["str", ident()]]
		elif accept("["):
			e = ["index", e, expr()]
			expect("]")
		elif accept(":"):
			var n = ident()
			expect("(")
			e = ["method", e, n, args()]
		elif accept("("):
			e = ["call", e, args()]
		else:
			break
	return e
func args():
	if accept(")"):
		return []
	var a = explist()
	expect(")")
	return a

func simple():
	var t = toks[p]
	if t[0] == "num":
		next()
		return ["lit", float(t[1])]
	if t[0] == "str":
		next()
		return ["lit", t[1]]
	if accept("nil"):
		return ["lit", null]
	if accept("true"):
		return ["lit", true]
	if accept("false"):
		return ["lit", false]
	if accept("function"):
		return body()
	if accept("{"):
		var items = []
		while err == "" and not accept("}"):
			var k = null
			var v
			if accept("["):
				k = expr()
				expect("]")
				expect("=")
				v = expr()
			elif t_is_key():
				k = ["lit", next()[1]]
				next()
				v = expr()
			else:
				v = expr()
			items.append([k, v])
			if not accept(","):
				accept(";")
		return ["table", items]
	return suffixed()
func t_is_key():
	return toks[p][0] == "name" and toks[p + 1][1] == "="

func expr(limit = 0):
	var left
	if peek() in ["not", "-", "#"]:
		var u = next()[1]
		left = ["un", u, expr(7)]
	else:
		left = simple()
	while err == "" and PREC.has(peek()) and PREC[peek()] > limit:
		var op = next()[1]
		var pr = PREC[op]
		left = ["bin", op, left, expr(pr - 1 if op in ["..", "^"] else pr)]
	return left

# ---------- runtime ----------
# true (and reports it) when a script touches a Destroy()ed object
func dead(o):
	if typeof(o) == TYPE_OBJECT and not is_instance_valid(o):
		fail("object was destroyed")
		return true
	return false
func truthy(v):
	return not (typeof(v) == TYPE_NIL or (typeof(v) == TYPE_BOOL and v == false))
func isnum(v):
	return typeof(v) == TYPE_REAL or typeof(v) == TYPE_INT
func tostr(v):
	if typeof(v) == TYPE_NIL:
		return "nil"
	if isnum(v) and not is_inf(v) and v == floor(v):
		return str(int(v))
	if typeof(v) == TYPE_BOOL:
		return "true" if v else "false"
	return str(v)
func table(d):
	var t = Table.new()
	for k in d:
		t.d[k] = d[k]
	return t

func start(src):
	for n in ["print", "wait", "pairs", "ipairs", "tostring", "tonumber"]:
		G.v[n] = Native.new(n)
	var m = {"pi": PI, "huge": INF}
	for n in ["random", "floor", "ceil", "abs", "sin", "cos", "sqrt", "min", "max", "rad"]:
		m[n] = Native.new(n)
	G.v["math"] = table(m)
	G.v["task"] = table({"wait": Native.new("wait")})
	G.v["Instance"] = table({"new": Native.new("inst")})
	G.v["Vector3"] = table({"new": Native.new("vec")})
	G.v["Color3"] = table({"new": Native.new("col"), "fromRGB": Native.new("rgb")})
	G.v["workspace"] = table({})
	G.v["player"] = host.avatar
	G.v["character"] = host.avatar
	G.v["game"] = table({"Workspace": G.v["workspace"], "Players": table({"LocalPlayer": host.avatar})})
	lex(src)
	var tree = block()
	if toks[p][0] != "eof":
		fail("unexpected '%s'" % toks[p][1])
	if err == "":
		run(tree, Scope.new(G))

func tick():
	steps += 1
	if steps > 100000:
		fail("script ran too long without wait()")

func run(list, sc):
	for s in list:
		if err != "":
			return ["ret", []]
		var r = exec(s, sc)
		if r is GDScriptFunctionState:
			r = yield(r, "completed")
		if r != null:
			return r
	return null

func many(list, sc):
	var out = []
	for i in list.size():
		var e = list[i]
		if i == list.size() - 1 and e[0] in ["call", "method"]:
			out += sync_call(e, sc)
		else:
			out.append(ev(e, sc))
	return out

func exec(s, sc):
	tick()
	match s[0]:
		"callstat":
			var r = do_call(s[1], sc)
			if r is GDScriptFunctionState:
				r = yield(r, "completed")
		"local":
			var vals = many(s[2], sc) if s[2] else []
			for i in s[1].size():
				sc.v[s[1][i]] = vals[i] if i < vals.size() else null
		"localfn":
			sc.v[s[1]] = null
			sc.v[s[1]] = ev(s[2], sc)
		"assign":
			var vals = many(s[2], sc)
			for i in s[1].size():
				assign(s[1][i], vals[i] if i < vals.size() else null, sc)
		"compound":
			assign(s[1], binop(s[2], ev(s[1], sc), ev(s[3], sc)), sc)
		"do":
			var r = run(s[1], Scope.new(sc))
			if r is GDScriptFunctionState:
				r = yield(r, "completed")
			return r
		"if":
			var chosen = s[2]
			for c in s[1]:
				if truthy(ev(c[0], sc)):
					chosen = c[1]
					break
			var r = run(chosen, Scope.new(sc))
			if r is GDScriptFunctionState:
				r = yield(r, "completed")
			return r
		"while", "repeat":
			var w = s[0] == "while"
			while err == "":
				tick()
				if w and not truthy(ev(s[1], sc)):
					break
				var inner = Scope.new(sc)
				var r = run(s[2] if w else s[1], inner)
				if r is GDScriptFunctionState:
					r = yield(r, "completed")
				if r != null:
					return null if r[0] == "break" else r
				if not w and truthy(ev(s[2], inner)):
					break
		"fornum":
			var i = ev(s[2], sc)
			var z = ev(s[3], sc)
			var step = ev(s[4], sc)
			if not (isnum(i) and isnum(z) and isnum(step)) or step == 0:
				fail("bad for loop numbers")
				return null
			while err == "" and ((step > 0 and i <= z) or (step < 0 and i >= z)):
				tick()
				var inner = Scope.new(sc)
				inner.v[s[1]] = float(i)
				var r = run(s[5], inner)
				if r is GDScriptFunctionState:
					r = yield(r, "completed")
				if r != null:
					return null if r[0] == "break" else r
				i += step
		"forin":
			var t = ev(s[2], sc)
			if not t is Table:
				fail("for-in needs a table")
				return null
			for k in t.d.keys():
				tick()
				if err != "":
					break
				var inner = Scope.new(sc)
				inner.v[s[1][0]] = k
				if s[1].size() > 1:
					inner.v[s[1][1]] = t.d.get(k)
				var r = run(s[3], inner)
				if r is GDScriptFunctionState:
					r = yield(r, "completed")
				if r != null:
					return null if r[0] == "break" else r
		"ret":
			return ["ret", many(s[1], sc) if s[1] else []]
		"break":
			return ["break"]
	return null

func assign(t, val, sc):
	if t[0] == "name":
		var s = sc.find(t[1])
		(s if s else G).v[t[1]] = val
		return
	if t[0] != "index":
		fail("cannot assign to that")
		return
	var o = ev(t[1], sc)
	var k = ev(t[2], sc)
	if dead(o):
		return
	if o is Table and typeof(k) != TYPE_NIL:
		if typeof(val) == TYPE_NIL:
			o.d.erase(k)
		else:
			o.d[k] = val
	elif typeof(o) == TYPE_OBJECT and o.has_method("lua_set"):
		if not o.lua_set(str(k), val):
			fail("cannot set " + str(k))
	else:
		fail("attempt to index " + tostr(o))

func do_call(e, sc):
	var f
	var a = []
	if e[0] == "method":
		var o = ev(e[1], sc)
		if dead(o):
			return []
		if typeof(o) == TYPE_OBJECT and o.has_method("lua_call"):
			if not o.lua_call(e[2], many(e[3], sc) if e[3] else []):
				fail("bad call or missing file: " + e[2])
			return []
		if not o is Table:
			fail("unknown method " + e[2])
			return []
		f = o.d.get(e[2])
		a = [o]
		if e[3]:
			a += many(e[3], sc)
	else:
		f = ev(e[1], sc)
		if e[2]:
			a = many(e[2], sc)
	return invoke(f, a)

func sync_call(e, sc):
	var r = do_call(e, sc)
	if r is GDScriptFunctionState:
		fail("wait() inside an expression is not supported")
		return []
	return r

func invoke(f, a):
	if err != "":
		return []
	if f is Fn:
		if depth > 100:
			fail("stack overflow")
			return []
		var sc = Scope.new(f.env)
		for i in f.params.size():
			sc.v[f.params[i]] = a[i] if i < a.size() else null
		depth += 1
		var r = run(f.body, sc)
		if r is GDScriptFunctionState:
			r = yield(r, "completed")
		depth -= 1
		return r[1] if r != null and r[0] == "ret" else []
	if f is Native:
		return native(f.id, a)
	fail("attempt to call " + tostr(f))
	return []

func native(id, a):
	var x = a[0] if a.size() > 0 else null
	var y = a[1] if a.size() > 1 else null
	var z = a[2] if a.size() > 2 else null
	match id:
		"print":
			var parts = PoolStringArray()
			for v in a:
				parts.append(tostr(v))
			host.log_line(parts.join(" "))
		"wait":
			yield(get_tree().create_timer(max(x if isnum(x) else 0.03, 0.03)), "timeout")
			steps = 0
		"pairs":
			return [x]
		"ipairs":
			if not x is Table:
				fail("ipairs needs a table")
				return [null]
			var list = Table.new()
			var i = 1.0
			while x.d.has(i):
				list.d[i] = x.d[i]
				i += 1
			return [list]
		"tostring":
			return [tostr(x)]
		"tonumber":
			return [float(x) if str(x).is_valid_float() else null]
		"inst":
			if str(x) != "Part":
				fail("only Instance.new(\"Part\") is supported")
				return [null]
			return [host.new_part()]
		_:
			for v in a:
				if not isnum(v):
					fail(id + " expects numbers")
					return [null]
			match id:
				"vec":
					return [Vector3(x, y, z) if a.size() == 3 else Vector3()]
				"col":
					return [Color(x, y, z) if a.size() == 3 else Color()]
				"rgb":
					return [Color(x / 255.0, y / 255.0, z / 255.0) if a.size() == 3 else Color()]
				"random":
					if a.size() == 0:
						return [randf()]
					var lo = x if a.size() > 1 else 1.0
					var hi = y if a.size() > 1 else x
					if floor(hi) < ceil(lo):
							fail("math.random: empty range")
							return [null]
						return [ceil(lo) + float(randi() % int(floor(hi) - ceil(lo) + 1))]
				"min", "max":
					var best = x
					for v in a:
						best = min(best, v) if id == "min" else max(best, v)
					return [best]
				_:
					if a.size() < 1:
						return [null]
					match id:
						"floor": return [floor(x)]
						"ceil": return [ceil(x)]
						"abs": return [abs(x)]
						"sin": return [sin(x)]
						"cos": return [cos(x)]
						"sqrt": return [sqrt(x)]
						"rad": return [deg2rad(x)]
	return []

func ev(e, sc):
	if err != "":
		return null
	match e[0]:
		"lit", "str":
			return e[1]
		"name":
			var s = sc.find(e[1])
			return s.v[e[1]] if s else null
		"paren":
			return ev(e[1], sc)
		"index":
			var o = ev(e[1], sc)
			var k = ev(e[2], sc)
			if dead(o):
				return null
			if o is Table:
				return o.d.get(k)
			if typeof(o) == TYPE_OBJECT and o.has_method("lua_get"):
				return o.lua_get(str(k))
			if typeof(o) == TYPE_VECTOR3 and k in ["X", "Y", "Z"]:
				return o[k.to_lower()]
			fail("attempt to index " + tostr(o))
		"call", "method":
			var r = sync_call(e, sc)
			return r[0] if r.size() > 0 else null
		"fn":
			var f = Fn.new()
			f.params = e[1]
			f.body = e[2]
			f.env = sc
			return f
		"table":
			var t = Table.new()
			var n = 1.0
			for it in e[1]:
				if it[0] == null:
					t.d[n] = ev(it[1], sc)
					n += 1
				else:
					t.d[ev(it[0], sc)] = ev(it[1], sc)
			return t
		"un":
			var v = ev(e[2], sc)
			if e[1] == "not":
				return not truthy(v)
			if e[1] == "-" and (isnum(v) or typeof(v) == TYPE_VECTOR3):
				return -v
			if e[1] == "#" and v is Table:
				var n = 0
				while v.d.has(float(n + 1)):
					n += 1
				return float(n)
			if e[1] == "#" and typeof(v) == TYPE_STRING:
				return float(v.length())
			fail("bad operand for " + e[1])
		"bin":
			var a = ev(e[2], sc)
			if e[1] == "and":
				return ev(e[3], sc) if truthy(a) else a
			if e[1] == "or":
				return a if truthy(a) else ev(e[3], sc)
			return binop(e[1], a, ev(e[3], sc))
	return null

func binop(op, a, b):
	var same = typeof(a) == typeof(b)
	if op == "==":
		return same and a == b
	if op == "~=":
		return not (same and a == b)
	if op == "..":
		return tostr(a) + tostr(b)
	var nums = isnum(a) and isnum(b)
	var vecs = same and typeof(a) == TYPE_VECTOR3
	match op:
		"+":
			if nums or vecs: return a + b
		"-":
			if nums or vecs: return a - b
		"*":
			if isnum(a) and typeof(b) == TYPE_VECTOR3: return b * a
			if nums or vecs or (typeof(a) == TYPE_VECTOR3 and isnum(b)): return a * b
		"/":
			if nums or (typeof(a) == TYPE_VECTOR3 and isnum(b)): return a / b
		"%":
			if nums: return fposmod(a, b)
		"^":
			if nums: return pow(a, b)
		_:
			if nums or (same and typeof(a) == TYPE_STRING):
				match op:
					"<": return a < b
					">": return a > b
					"<=": return a <= b
					">=": return a >= b
	fail("bad operands for " + op)
	return null
