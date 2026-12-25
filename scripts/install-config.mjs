import { spawnSync } from "node:child_process";
import { randomBytes } from "node:crypto";
import { mkdir, readFile, rename, unlink, writeFile, chmod } from "node:fs/promises";
import { join } from "node:path";
import { createInterface } from "node:readline/promises";
import { Writable } from "node:stream";
import { parseEnv } from "node:util";
import { pathToFileURL } from "node:url";

const groups = {
  "Telegram and OpenCode": [
    "TELEGRAM_BOT_TOKEN", "TELEGRAM_ALLOWED_USER_ID", "OPENCODE_SERVER_VERSION",
    "OPENCODE_SERVER_PASSWORD", "OPENCODE_API_URL", "OPENCODE_SERVER_USERNAME",
    "OPENCODE_AUTO_RESTART_ENABLED", "OPENCODE_MONITOR_INTERVAL_SEC",
  ],
  "Models and agent": [
    "OPENCODE_MODEL_PROVIDER", "OPENCODE_MODEL_ID", "INLINE_MODEL_PROVIDER", "INLINE_MODEL_ID",
    "INLINE_MODEL_VARIANT", "AGENT_CONTEXT_NOTE", "AGENT_HOST_NOTE", "AUTO_COMPACT_THRESHOLD_PERCENT",
  ],
  "Telegram network": ["TELEGRAM_PROXY_URL", "TELEGRAM_API_ROOT", "TELEGRAM_PROXY_SECRET", "TELEGRAM_FORCE_IPV4"],
  "Speech recognition": ["STT_API_URL", "STT_API_KEY", "STT_MODEL", "STT_LANGUAGE", "STT_REQUEST_FORMAT", "STT_NOTE_PROMPT"],
  "Spoken replies": ["TTS_PROVIDER", "TTS_API_URL", "TTS_API_KEY", "TTS_MODEL", "TTS_VOICE", "GOOGLE_APPLICATION_CREDENTIALS"],
  "Documents and video": ["DOC_EXTRACTOR_URL", "DOC_EXTRACTOR_API_KEY", "FFMPEG_PATH", "FFPROBE_PATH", "OPEN_BROWSER_ROOTS", "CODE_FILE_MAX_SIZE_KB", "OUTPUT_FILE_ENABLED", "OUTPUT_FILE_THRESHOLD_CHARS"],
  "GitHub and deployment": ["GH_TOKEN", "GIT_USER_NAME", "GIT_USER_EMAIL", "VERCEL_TOKEN"],
  "Bot limits and settings": [
    "BOT_LOCALE", "LOG_LEVEL", "LOG_RETENTION", "BOT_HEALTH_PORT", "MESSAGE_FORMAT_MODE",
    "MESSAGE_MERGE_WINDOW_MS", "SESSIONS_LIST_LIMIT", "MESSAGES_LIST_LIMIT", "MODELS_LIST_LIMIT",
    "PROJECTS_LIST_LIMIT", "COMMANDS_LIST_LIMIT", "PROJECTS_EXCLUDED_PATHS", "TRACK_BACKGROUND_SESSIONS",
    "TASK_LIMIT", "SCHEDULED_TASK_EXECUTION_TIMEOUT_MINUTES", "SCHEDULED_TASK_DISABLE_NOTIFICATION",
    "BASH_TOOL_DISPLAY_MAX_LENGTH", "INITIAL_SETTINGS_PRESET",
  ],
};
// The Linux console (TERM=linux) cannot render Persian shaping; show
// English labels there. Graphical/SSH terminals keep Persian.
const TERM_VAL = process.env.TERM || "";
const UI_EN =
  TERM_VAL === "linux" ||
  TERM_VAL === "dumb" ||
  (!process.env.SSH_CONNECTION &&
    !process.env.SSH_TTY &&
    (TERM_VAL.startsWith("screen") || TERM_VAL.startsWith("tmux")));
const L = (fa, en) => (UI_EN ? en : fa);

const required = new Set(["TELEGRAM_BOT_TOKEN", "TELEGRAM_ALLOWED_USER_ID", "OPENCODE_MODEL_PROVIDER", "OPENCODE_MODEL_ID"]);
const isSecret = (key) => /TOKEN|PASSWORD|API_KEY|SECRET|PROXY_URL/i.test(key);
const defaults = {
  OPENCODE_SERVER_VERSION: "v2", OPENCODE_SERVER_USERNAME: "opencode",
  OPENCODE_MODEL_PROVIDER: "opencode", OPENCODE_MODEL_ID: "muse-spark-1.3-contributor-free",
};

export function encodeValue(value) {
  // dotenv does not interpret arbitrary backslash escapes. Round-trip candidates
  // rather than writing a value that a later launch would parse differently.
  if (!/[\r\n\0]/u.test(value)) {
    for (const quote of ["", "'", '"', "`"]) {
      const encoded = `${quote}${value}${quote}`;
      if (parseEnv(`VALUE=${encoded}`)["VALUE"] === value) return encoded;
    }
  }
  throw new Error("Value cannot safely be saved as a single dotenv line.");
}

async function readConfig(file) {
  try { return parseEnv(await readFile(file, "utf8")); }
  catch (error) { if (error.code === "ENOENT") return {}; throw error; }
}

async function saveConfig(home, values) {
  const body = Object.entries(values).map(([key, value]) => `${key}=${encodeValue(value)}`).join("\n");
  await savePrivateFile(home, ".env", `${body}\n`);
}

async function savePrivateFile(home, name, body) {
  await mkdir(home, { recursive: true, mode: 0o700 });
  const target = join(home, name);
  const temp = `${target}.${randomBytes(8).toString("hex")}.tmp`;
  try {
    await writeFile(temp, body, { mode: 0o600, flag: "wx" });
    await rename(temp, target);
    await chmod(target, 0o600);
  } finally {
    await unlink(temp).catch(() => {});
  }
}

async function compatibilityMenu(home) {
  const file = "telegram-compatibility.json";
  const prompt = createInterface({ input: process.stdin, output: process.stdout });
  try {
    for (;;) {
      const values = await readFile(join(home, file), "utf8").then(JSON.parse).catch((error) => {
        if (error.code === "ENOENT") return {};
        throw error;
      });
      if (!values || typeof values !== "object" || Array.isArray(values)) throw new Error("Invalid Telegram compatibility settings.");
      const state = (key) => values[key] === false ? "off" : "on";
      process.stdout.write(`\nFor older Telegram clients, turn off both settings.\n1) Rich text (${state("richText")})\n2) Live updates (${state("liveUpdates")})\n3) Turn both off (Telegram 12.2.10)\n0) Back\n`);
      const choice = (await prompt.question("> ")).trim();
      if (choice === "0" || !choice) return;
      if (choice === "1") values.richText = values.richText === false;
      else if (choice === "2") values.liveUpdates = values.liveUpdates === false;
      else if (choice === "3") { values.richText = false; values.liveUpdates = false; }
      else continue;
      await savePrivateFile(home, file, JSON.stringify(values));
    }
  } finally { prompt.close(); }
}

function validationError(key, value) {
  if (!value) return "";
  if (key === "TELEGRAM_BOT_TOKEN" && !/^\d+:[\w-]+$/.test(value)) return "Use the token from BotFather.";
  if (key === "TELEGRAM_ALLOWED_USER_ID" && !/^\d+(?:\s*,\s*\d+)*$/.test(value)) return "Use numeric user IDs separated by commas, with the owner first.";
  if (key === "OPENCODE_SERVER_VERSION" && !["v1", "v2"].includes(value)) return "Choose v1 or v2.";
  if (key === "INITIAL_SETTINGS_PRESET") {
    try { const parsed = JSON.parse(value); if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) return ""; } catch {}
    return "Enter a JSON object.";
  }
  if (key.endsWith("_URL") || key === "TELEGRAM_API_ROOT") {
    try {
      const { protocol, username, password } = new URL(value);
      if (["http:", "https:"].includes(protocol) && !(key === "OPENCODE_API_URL" && (username || password))) return "";
      if (key === "TELEGRAM_PROXY_URL" && ["socks:", "socks4:", "socks4a:", "socks5:", "socks5h:"].includes(protocol)) return "";
    } catch {}
    return "Enter a supported URL; put OpenCode credentials in their separate fields.";
  }
  return "";
}

async function configure(home, values) {
  return promptConfiguration(home, values);
}

const aiEnvironmentKeys = [
  ...groups["Telegram and OpenCode"].filter((key) => key.startsWith("OPENCODE_")),
  ...groups["Models and agent"],
  ...groups["GitHub and deployment"],
];

async function promptConfiguration(home, values, onlyKeys) {
  if (!process.stdin.isTTY || !process.stdout.isTTY) throw new Error("Configuration needs an interactive terminal.");
  let hide = false;
  const output = new Writable({ write(chunk, _, done) { if (!hide) process.stdout.write(chunk); done(); } });
  const prompt = createInterface({ input: process.stdin, output, terminal: true, historySize: 0 });
  prompt.on("SIGINT", () => { prompt.close(); process.exitCode = 130; });
  async function ask(key) {
    const mandatory = required.has(key) || (key === "OPENCODE_SERVER_PASSWORD" && values.OPENCODE_SERVER_VERSION === "v2");
    const defaultValue = defaults[key];
    for (;;) {
      const current = values[key] || defaultValue;
      const secret = isSecret(key);
      const status = current ? (secret ? " [saved]" : ` [${current}]`) : "";
      let answer;
      try {
        if (secret) { process.stdout.write(`${key} (${mandatory ? "required" : "optional"})${status}: `); hide = true; }
        answer = await prompt.question(secret ? "" : `${key} (${mandatory ? "required" : "optional"})${status}: `);
      } finally { if (hide) process.stdout.write("\n"); hide = false; }
      const trimmed = answer.trim();
      if (trimmed === "-" && !mandatory) { delete values[key]; return; }
      const next = (secret && answer.length && trimmed ? answer : trimmed) || current;
      if (!next && mandatory) { process.stdout.write("This setting is required.\n"); continue; }
      const problem = validationError(key, next);
      if (problem) { process.stdout.write(`${problem}\n`); continue; }
      if (next) {
        try { encodeValue(next); } catch { process.stdout.write("That value cannot be saved safely.\n"); continue; }
        values[key] = next;
      }
      return;
    }
  }
  try {
    process.stdout.write("Enter keeps the current value or default. A single '-' clears an optional value. Secrets are hidden.\n");
    if (onlyKeys) {
      for (const key of onlyKeys) await ask(key);
      await saveConfig(home, values);
      process.stdout.write("AI environment saved (0600). Restart the bot to apply. For a separately managed OpenCode server, add Git/deployment credentials to that server's environment as well.\n");
      return;
    }
    for (const key of ["TELEGRAM_BOT_TOKEN", "TELEGRAM_ALLOWED_USER_ID", "OPENCODE_SERVER_VERSION", "OPENCODE_API_URL", "OPENCODE_SERVER_PASSWORD", "OPENCODE_MODEL_PROVIDER", "OPENCODE_MODEL_ID"]) await ask(key);
    const entries = Object.entries(groups);
    for (;;) {
      entries.forEach(([label], index) => process.stdout.write(`${index + 1}) ${label}\n`));
      const choice = (await prompt.question("Optional settings: select a section, 'all', or Enter to save: ")).trim();
      if (!choice) break;
      const selected = choice === "all" ? entries : [entries[Number(choice) - 1]].filter(Boolean);
      if (!selected.length) { process.stdout.write("Unknown section.\n"); continue; }
      for (const [, keys] of selected) for (const key of keys) await ask(key);
    }
    if (values.TELEGRAM_PROXY_URL && values.TELEGRAM_API_ROOT) throw new Error("Set only one Telegram proxy mode, then retry.");
    await saveConfig(home, values);
    process.stdout.write("Configuration saved with permissions 0600. Existing bot/services were not restarted.\n");
  } finally { prompt.close(); }
}

async function quickConfigure(home, values) {
  if (!process.stdin.isTTY || !process.stdout.isTTY) throw new Error("Configuration needs an interactive terminal.");
  let hide = false;
  const output = new Writable({ write(chunk, _, done) { if (!hide) process.stdout.write(chunk); done(); } });
  const prompt = createInterface({ input: process.stdin, output, terminal: true, historySize: 0 });
  prompt.on("SIGINT", () => { prompt.close(); process.exitCode = 130; });

  const total = 4;
  const header = (index, text) => process.stdout.write(`\n  \x1b[1m\x1b[36m${index}/${total}\x1b[0m \x1b[1m${text}\x1b[0m\n`);
  const hint = (text) => process.stdout.write(`     \x1b[2m${text}\x1b[0m\n`);

  async function ask(key, label, options = {}) {
    const { secret = isSecret(key), hint: hintText, defaultValue = values[key] || defaults[key] || "" } = options;
    for (;;) {
      const shown = defaultValue && !secret ? ` [${defaultValue}]` : defaultValue && secret ? " [saved]" : "";
      process.stdout.write(`  ${label}${shown}: `);
      let answer;
      try {
        if (secret) hide = true;
        answer = await prompt.question("");
      } finally {
        if (hide) process.stdout.write("\n");
        hide = false;
      }
      const trimmed = answer.trim();
      const next = (secret && answer.length && trimmed ? answer : trimmed) || defaultValue;
      if (!next) {
        process.stdout.write(`  \x1b[33m${L("این مقدار الزامی است.", "This value is required.")}\x1b[0m\n`);
        continue;
      }
      const problem = validationError(key, next);
      if (problem) {
        process.stdout.write(`  \x1b[33m${problem}\x1b[0m\n`);
        continue;
      }
      try { encodeValue(next); } catch {
        process.stdout.write(`  \x1b[33m${L("این مقدار قابل ذخیره نیست.", "This value cannot be saved.")}\x1b[0m\n`);
        continue;
      }
      if (hintText) hint(hintText);
      return next;
    }
  }

  try {
    process.stdout.write(`  \x1b[2m${L("Enter مقدار پیش‌فرض را نگه می‌دارد. مقادیر حساس هنگام تایپ نمایش داده نمی‌شوند.", "Enter keeps the default. Secrets are hidden while typing.")}\x1b[0m\n`);

    header(1, L("توکن ربات تلگرام", "Telegram bot token"));
    hint(L("از @BotFather با دستور /newbot بگیر.", "Get it from @BotFather with /newbot."));
    values.TELEGRAM_BOT_TOKEN = await ask("TELEGRAM_BOT_TOKEN", L("توکن ربات", "Bot token"));

    header(2, L("شناسه عددی تلگرام شما (مالک)", "Your numeric Telegram ID (owner)"));
    hint(L("از @userinfobot بگیر. نام کاربری قبول نیست.", "Get it from @userinfobot. Usernames are not accepted."));
    values.TELEGRAM_ALLOWED_USER_ID = await ask("TELEGRAM_ALLOWED_USER_ID", L("شناسه عددی", "Numeric ID"));

    header(3, L("زبان و مدل", "Language & model"));
    hint(L("زبان رابط ربات؛ پیش‌فرض فارسی است.", "Bot UI language; default is Persian."));
    const LOCALE_ALIASES = {
      persian: "fa", farsi: "fa", "\u0641\u0627\u0631\u0633\u06cc": "fa", english: "en", arabic: "ar",
      german: "de", deutsch: "de", french: "fr", spanish: "es", italian: "it",
      korean: "ko", portuguese: "pt", russian: "ru", turkish: "tr",
      chinese: "zh", indonesian: "id",
    };
    const SUPPORTED_LOCALES = new Set(["en", "ar", "de", "es", "fa", "fr", "id", "it", "ko", "pt", "ru", "tr", "zh"]);
    let locale = await ask("BOT_LOCALE", L("زبان (fa/en/de/...)", "Language (fa/en/de/...)"), { defaultValue: values.BOT_LOCALE || "fa" });
    for (;;) {
      const normalized = locale.trim().toLowerCase();
      const code = LOCALE_ALIASES[normalized] || normalized;
      if (SUPPORTED_LOCALES.has(code)) { locale = code; break; }
      process.stdout.write(`  \x1b[33m${L("زبان پشتیبانی نمی‌شود؛ کد دوحرفی مثل fa یا en بزن.", "Language not supported; enter a two-letter code like fa or en.")}\x1b[0m\n`);
      locale = await ask("BOT_LOCALE", L("زبان (fa/en/de/...)", "Language (fa/en/de/...)"), { defaultValue: values.BOT_LOCALE || "fa" });
    }
    values.BOT_LOCALE = locale;
    const currentModel = values.OPENCODE_MODEL_PROVIDER && values.OPENCODE_MODEL_ID
      ? `${values.OPENCODE_MODEL_PROVIDER}/${values.OPENCODE_MODEL_ID}`
      : "opencode/muse-spark-1.3-contributor-free";
    let model = await ask("OPENCODE_MODEL", L("مدل (provider/model)", "Model (provider/model)"), { defaultValue: currentModel });
    for (;;) {
      model = model.trim();
      const slash = model.indexOf("/");
      if (slash >= 1 && slash < model.length - 1) break;
      if (model && !model.includes("/")) {
        // Bare model id: complete it with the provider from the current/default model.
        model = `${currentModel.split("/")[0]}/${model}`;
        break;
      }
      process.stdout.write(`  \x1b[33m${L("مدل باید به شکل provider/model باشد.", "Model must be in provider/model form.")}\x1b[0m\n`);
      model = await ask("OPENCODE_MODEL", L("مدل (provider/model)", "Model (provider/model)"), { defaultValue: currentModel });
    }
    const slash = model.indexOf("/");
    values.OPENCODE_MODEL_PROVIDER = model.slice(0, slash);
    values.OPENCODE_MODEL_ID = model.slice(slash + 1);

    header(4, L("اتصال به OpenCode", "OpenCode connection"));
    values.OPENCODE_SERVER_VERSION = values.OPENCODE_SERVER_VERSION || "v2";
    values.OPENCODE_SERVER_USERNAME = values.OPENCODE_SERVER_USERNAME || "opencode";
    if (process.env.EASY_OPENCODE_URL) values.OPENCODE_API_URL = process.env.EASY_OPENCODE_URL;
    if (process.env.EASY_OPENCODE_PASSWORD) values.OPENCODE_SERVER_PASSWORD = process.env.EASY_OPENCODE_PASSWORD;
    if (!values.OPENCODE_SERVER_PASSWORD) {
      hint(L("رمز سرویس OpenCode؛ اگر سرویس محلی است در فایل وضعیت ذخیره شده است.", "OpenCode service password; for a local service it is stored in the state file."));
      values.OPENCODE_SERVER_PASSWORD = await ask("OPENCODE_SERVER_PASSWORD", L("رمز سرور OpenCode", "OpenCode server password"), { secret: true });
    }
    values.OPENCODE_AUTO_RESTART_ENABLED = "true";
    process.stdout.write(`  \x1b[32m✔\x1b[0m ${L("اتصال OpenCode تنظیم شد", "OpenCode connection configured")}\n`);

    await saveConfig(home, values);
    const masked = values.TELEGRAM_BOT_TOKEN ? `${values.TELEGRAM_BOT_TOKEN.slice(0, 6)}…` : "-";
    process.stdout.write(`\n  \x1b[32m✔\x1b[0m ${L("تنظیمات ذخیره شد", "Settings saved")} (0600)\n`);
    process.stdout.write(`     ${L("توکن:", "Token:")} ${masked}   |   ${L("مالک:", "Owner:")} ${values.TELEGRAM_ALLOWED_USER_ID}   |   ${L("زبان:", "Language:")} ${values.BOT_LOCALE}\n`);
    process.stdout.write(`     ${L("مدل:", "Model:")} ${values.OPENCODE_MODEL_PROVIDER}/${values.OPENCODE_MODEL_ID}\n`);
  } finally {
    prompt.close();
  }
}

function providerAction(action, provider, values) {
  const env = { ...process.env };
  const v2 = values.OPENCODE_SERVER_VERSION !== "v1";
  if (action === "switch" && !v2) throw new Error("Switching active accounts requires OpenCode V2.");
  if (provider && provider.startsWith("-")) throw new Error("Enter a provider ID, not a CLI option.");
  const args = ["auth", action === "accounts" ? "list" : action];
  if (v2 && values.OPENCODE_API_URL) {
    if (validationError("OPENCODE_API_URL", values.OPENCODE_API_URL)) throw new Error("Invalid OpenCode server URL.");
    args.push("--server", values.OPENCODE_API_URL);
    for (const key of ["OPENCODE_SERVER_USERNAME", "OPENCODE_SERVER_PASSWORD"]) {
      if (values[key]) env[key] = values[key];
    }
  }
  if (provider) args.push(provider);
  const result = spawnSync("opencode", args, { env, stdio: "inherit" });
  if (result.error?.code === "ENOENT") throw new Error("Install the OpenCode CLI or add it to PATH first.");
  if (result.error) throw result.error;
  process.exitCode = result.status ?? 1;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const home = process.env.OPENCODE_TELEGRAM_HOME;
    if (!home) throw new Error("Run install.sh to establish the bot's config directory.");
    const [action, provider] = process.argv.slice(2);
    if (action === "compat") await compatibilityMenu(home);
    else if (action === "legacy") {
      await savePrivateFile(home, "telegram-compatibility.json", JSON.stringify({ richText: false, liveUpdates: false }));
      process.stdout.write("Telegram compatibility mode enabled. Rich text and Live updates are off.\n");
    }
    else if (action === "ai-env") await promptConfiguration(home, await readConfig(join(home, ".env")), aiEnvironmentKeys);
    else if (action === "configure") await configure(home, await readConfig(join(home, ".env")));
    else if (action === "quick") await quickConfigure(home, await readConfig(join(home, ".env")));
    else if (["login", "accounts", "switch"].includes(action)) providerAction(action, provider, await readConfig(join(home, ".env")));
    else throw new Error("Invalid installer action.");
  } catch (error) {
    process.stderr.write(`Error: ${error.message}\n`);
    process.exitCode ||= 1;
  }
}
