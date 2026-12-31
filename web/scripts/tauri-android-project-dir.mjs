import { spawnSync } from "node:child_process";
import { dirname, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

function getRegistryAndroidProjectDir(webDir, packageName, androidSubdirectory) {
  const manifestPath = resolve(webDir, "src-tauri/Cargo.toml");
  const result = spawnSync(
    "cargo",
    ["metadata", "--locked", "--format-version", "1", "--manifest-path", manifestPath],
    {
      cwd: webDir,
      encoding: "utf8",
      maxBuffer: 16 * 1024 * 1024,
      stdio: ["ignore", "pipe", "inherit"],
    },
  );

  if (result.error) throw result.error;
  if (result.status !== 0) {
    throw new Error("cargo metadata failed while locating " + packageName + "'s Android Gradle project.");
  }

  let metadata;
  try {
    metadata = JSON.parse(result.stdout);
  } catch (error) {
    throw new Error("cargo metadata returned invalid JSON: " + String(error));
  }

  const packages = metadata.packages.filter(
    (pkg) => pkg.name === packageName && pkg.source?.startsWith("registry+"),
  );
  if (packages.length !== 1) {
    throw new Error(
      "Expected exactly one registry " + packageName + " package in Cargo metadata, found " +
        packages.length +
        ".",
    );
  }

  return resolve(dirname(packages[0].manifest_path), androidSubdirectory);
}

export function getTauriAndroidProjectDir(webDir) {
  return getRegistryAndroidProjectDir(webDir, "tauri", "mobile/android");
}

export function getTauriNotificationAndroidProjectDir(webDir) {
  return getRegistryAndroidProjectDir(webDir, "tauri-plugin-notification", "android");
}

if (
  process.argv[1] &&
  import.meta.url === pathToFileURL(resolve(process.argv[1])).href
) {
  const scriptDir = dirname(fileURLToPath(import.meta.url));
  const webDir = resolve(scriptDir, "..");
  const projectDir = process.argv[2] === "tauri-plugin-notification"
    ? getTauriNotificationAndroidProjectDir(webDir)
    : getTauriAndroidProjectDir(webDir);
  process.stdout.write(projectDir + "\n");
}
