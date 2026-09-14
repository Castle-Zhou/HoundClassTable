// JSONC 解析：去掉行注释、块注释与尾逗号。
// 注释与逗号处理都要跳过字符串内部（"..." 中的 // 不是注释）。

/** 去掉 // 行注释与块注释，字符串内部原样保留。 */
export function stripJsoncComments(source: string): string {
  let out = "";
  let i = 0;
  const n = source.length;
  let inString = false;

  while (i < n) {
    const ch = source[i];

    if (inString) {
      out += ch;
      if (ch === "\\") {
        // 转义字符：下一个字符原样输出，避免 \" 结束字符串的误判
        if (i + 1 < n) out += source[i + 1];
        i += 2;
        continue;
      }
      if (ch === '"') inString = false;
      i++;
      continue;
    }

    if (ch === '"') {
      inString = true;
      out += ch;
      i++;
      continue;
    }

    if (ch === "/" && source[i + 1] === "/") {
      // 行注释：跳到行尾（换行符本身保留，避免把两行粘成一行）
      i += 2;
      while (i < n && source[i] !== "\n") i++;
      continue;
    }

    if (ch === "/" && source[i + 1] === "*") {
      // 块注释：跳到结束标记（用空白占位，保持 token 分隔）
      i += 2;
      while (i < n && !(source[i] === "*" && source[i + 1] === "/")) {
        out += source[i] === "\n" ? "\n" : " ";
        i++;
      }
      i += 2;
      out += " ";
      continue;
    }

    out += ch;
    i++;
  }

  return out;
}

/** 去掉尾逗号（对象/数组收尾前的逗号），同样跳过字符串内部。 */
export function stripTrailingCommas(source: string): string {
  let out = "";
  let i = 0;
  const n = source.length;
  let inString = false;

  while (i < n) {
    const ch = source[i];

    if (inString) {
      out += ch;
      if (ch === "\\") {
        if (i + 1 < n) out += source[i + 1];
        i += 2;
        continue;
      }
      if (ch === '"') inString = false;
      i++;
      continue;
    }

    if (ch === '"') {
      inString = true;
      out += ch;
      i++;
      continue;
    }

    if (ch === ",") {
      // 向后看：下一个非空白字符若是 } 或 ]，则丢弃该逗号
      let j = i + 1;
      while (j < n && /\s/.test(source[j])) j++;
      if (j < n && (source[j] === "}" || source[j] === "]")) {
        i++;
        continue;
      }
    }

    out += ch;
    i++;
  }

  return out;
}

/** 解析 JSONC 文本为 JS 值。 */
export function parseJsonc(source: string): unknown {
  return JSON.parse(stripTrailingCommas(stripJsoncComments(source)));
}
