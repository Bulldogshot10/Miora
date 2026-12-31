
type Token =
  | { kind: "number" | "string" | "identifier" | "operator" | "eof"; value: string };

function tokenize(source: string): Token[] {
  source = source.trim();
  const tokens: Token[] = [];
  const pattern = /\s*(?:(\d+(?:\.\d+)?)|"((?:\\.|[^"])*)"|'((?:\\.|[^'])*)'|([A-Za-z_][A-Za-z0-9_.]*)|(>=|<=|==|!=|&&|\|\||[()+\-*/%,<>!]))/gy;
  let index = 0;

  while (index < source.length) {
    pattern.lastIndex = index;
    const match = pattern.exec(source);
    if (!match) throw new Error("Unsupported formula syntax near: " + source.slice(index, index + 12));
    index = pattern.lastIndex;

    if (match[1] !== undefined) tokens.push({ kind: "number", value: match[1] });
    else if (match[2] !== undefined) tokens.push({ kind: "string", value: match[2].replace(/\\(["\\])/g, "$1") });
    else if (match[3] !== undefined) tokens.push({ kind: "string", value: match[3].replace(/\\(['\\])/g, "$1") });
    else if (match[4] !== undefined) tokens.push({ kind: "identifier", value: match[4] });
    else tokens.push({ kind: "operator", value: match[5] });
  }
  tokens.push({ kind: "eof", value: "" });
  return tokens;
}

class FormulaParser {
  private index = 0;

  constructor(
    private readonly tokens: Token[],
    private readonly values: Record<string, unknown>,
    private readonly propertyNames: Record<string, string>,
  ) {}

  private peek(): Token {
    return this.tokens[this.index];
  }

  private take(): Token {
    return this.tokens[this.index++];
  }

  private match(value: string): boolean {
    if (this.peek().value !== value) return false;
    this.take();
    return true;
  }

  private expect(value: string): void {
    if (!this.match(value)) throw new Error("Expected " + value + " in formula.");
  }

  parse(): unknown {
    const value = this.parseOr();
    if (this.peek().kind !== "eof") throw new Error("Unexpected token " + this.peek().value);
    return value;
  }

  private parseOr(): unknown {
    let value = this.parseAnd();
    while (this.match("||")) {
      const right = this.parseAnd();
      value = Boolean(value) || Boolean(right);
    }
    return value;
  }

  private parseAnd(): unknown {
    let value = this.parseCompare();
    while (this.match("&&")) {
      const right = this.parseCompare();
      value = Boolean(value) && Boolean(right);
    }
    return value;
  }

  private parseCompare(): unknown {
    let value = this.parseAdd();
    while ([">", ">=", "<", "<=", "==", "!="].includes(this.peek().value)) {
      const op = this.take().value;
      const right = this.parseAdd();
      if (op === ">") value = (value as never) > (right as never);
      else if (op === ">=") value = (value as never) >= (right as never);
      else if (op === "<") value = (value as never) < (right as never);
      else if (op === "<=") value = (value as never) <= (right as never);
      else if (op === "==") value = value === right;
      else value = value !== right;
    }
    return value;
  }

  private parseAdd(): unknown {
    let value = this.parseMultiply();
    while (this.peek().value === "+" || this.peek().value === "-") {
      const op = this.take().value;
      const right = this.parseMultiply();
      value = op === "+"
        ? (typeof value === "string" || typeof right === "string"
          ? String(value ?? "") + String(right ?? "")
          : Number(value) + Number(right))
        : Number(value) - Number(right);
    }
    return value;
  }

  private parseMultiply(): unknown {
    let value = this.parseUnary();
    while (["*", "/", "%"].includes(this.peek().value)) {
      const op = this.take().value;
      const right = Number(this.parseUnary());
      if (op === "*") value = Number(value) * right;
      else if (op === "/") value = right === 0 ? null : Number(value) / right;
      else value = right === 0 ? null : Number(value) % right;
    }
    return value;
  }

  private parseUnary(): unknown {
    if (this.match("!")) return !this.parseUnary();
    if (this.match("-")) return -Number(this.parseUnary());
    if (this.match("+")) return Number(this.parseUnary());
    return this.parsePrimary();
  }

  private parsePrimary(): unknown {
    const token = this.take();
    if (token.kind === "number") return Number(token.value);
    if (token.kind === "string") return token.value;
    if (token.value === "(") {
      const value = this.parseOr();
      this.expect(")");
      return value;
    }
    if (token.kind === "identifier") {
      if (token.value === "true") return true;
      if (token.value === "false") return false;
      if (token.value === "null") return null;
      if (this.match("(")) {
        const args: unknown[] = [];
        if (!this.match(")")) {
          do { args.push(this.parseOr()); } while (this.match(","));
          this.expect(")");
        }
        return this.call(token.value, args);
      }
      return this.values[token.value] ?? this.values[this.propertyNames[token.value]] ?? null;
    }
    throw new Error("Unexpected formula value: " + token.value);
  }

  private call(name: string, args: unknown[]): unknown {
    const [a, b, c] = args;
    switch (name) {
      case "prop":
        return this.values[String(a)] ?? this.values[this.propertyNames[String(a)]] ?? null;
      case "if":
        return a ? b : c;
      case "concat":
        return args.map(value => value ?? "").join("");
      case "upper":
        return String(a ?? "").toUpperCase();
      case "lower":
        return String(a ?? "").toLowerCase();
      case "length":
        return String(a ?? "").length;
      case "empty":
        return a === null || a === undefined || a === "";
      case "contains":
        return String(a ?? "").includes(String(b ?? ""));
      case "round": {
        const digits = b === undefined || b === null ? 0 : Number(b);
        if (!Number.isInteger(digits) || digits < 0 || digits > 20) {
          throw new Error("round precision must be an integer between 0 and 20.");
        }
        return Number(Number(a).toFixed(digits));
      }
      case "abs":
        return Math.abs(Number(a));
      case "min":
        return Math.min(...args.map(Number));
      case "max":
        return Math.max(...args.map(Number));
      case "dateBetween": {
        const start = Date.parse(String(a));
        const end = Date.parse(String(b));
        if (!Number.isFinite(start) || !Number.isFinite(end)) return null;
        const unit = String(c || "days");
        const divisor = unit === "hours" ? 3_600_000
          : unit === "minutes" ? 60_000
          : unit === "weeks" ? 604_800_000
          : 86_400_000;
        return Math.floor(Math.abs(end - start) / divisor);
      }
      default:
        throw new Error("Unknown formula function: " + name);
    }
  }
}

export interface FormulaProperty {
  id: string;
  name: string;
}

export function evaluateWorkspaceFormula(
  expression: string,
  values: Record<string, unknown>,
  properties: FormulaProperty[],
): unknown {
  if (expression.length > 4_000) throw new Error("Formula is too long.");
  const names: Record<string, string> = {};
  for (const property of properties) names[property.name] = property.id;
  return new FormulaParser(tokenize(expression), values, names).parse();
}
