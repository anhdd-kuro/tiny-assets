import os from 'node:os';
import path from 'node:path';
import { SettingsStore } from '../main/features/settings/store.ts';
import { collectFiles } from '../main/features/compression/files.ts';
import { translations } from '../shared/locales.ts';
import { createTranslator } from '../shared/localization.ts';
import { DATA_DIRECTORY } from '../shared/app.ts';
import type { Language, S3Credentials } from '../shared/contracts.ts';
import { CLIArgumentError, detectLanguage, parseArguments, type ParsedArguments } from './arguments.ts';
import { messages } from './messages.ts';

function describe(error: unknown, language: Language): string {
  const key = error instanceof Error ? error.message : String(error);
  const dictionary = { ...translations[language], ...messages[language] };
  const translate = createTranslator(language, dictionary);
  if (dictionary[key]) return translate(key, { value: error instanceof CLIArgumentError ? error.argument ?? '' : '' });
  return `${translate('error.operationFailed')} ${key}`;
}

function environmentCredentials(): S3Credentials | null {
  const accessKeyId = process.env.AWS_ACCESS_KEY_ID;
  const secretAccessKey = process.env.AWS_SECRET_ACCESS_KEY;
  if (!accessKeyId || !secretAccessKey) return null;
  return { accessKeyId, secretAccessKey, ...(process.env.AWS_SESSION_TOKEN ? { sessionToken: process.env.AWS_SESSION_TOKEN } : {}) };
}

async function main(): Promise<number> {
  const settingsFile = path.join(os.homedir(), 'Library', 'Application Support', DATA_DIRECTORY, 'settings.json');
  const settings = new SettingsStore(settingsFile).value;
  const args = process.argv.slice(2);
  const language = detectLanguage(args, settings.language);
  let parsed: ParsedArguments;
  try { parsed = parseArguments(args, settings); }
  catch (error) { console.error(describe(error, language)); return 2; }
  if (parsed.help) { console.log(messages[language]['cli.usage']); return 0; }
  if (!parsed.paths.length) { console.error(messages[language]['cli.inputRequired']); return 1; }
  let files: string[];
  try { files = await collectFiles(parsed.paths); }
  catch (error) { console.error(describe(error, language)); return 1; }
  if (!files.length) { console.error(translations[language]['error.noImages']); return 1; }
  const { compressFile } = await import('../main/features/compression/compressor.ts');
  const s3 = parsed.options.s3 ? new (await import('../main/features/s3/service.ts')).S3Service({
    getOptions: () => ({ enabled: true, region: settings.s3Region, bucket: settings.s3Bucket, prefix: settings.s3Prefix }),
    getCredentials: environmentCredentials,
  }) : null;
  let exitCode = 0;
  for (const file of files) {
    try {
      const result = await compressFile(file, parsed.options);
      const status = translations[language][result.skipped ? 'queue.noReduction' : 'common.done'];
      const size = (bytes: number): string => `${new Intl.NumberFormat(language, { maximumFractionDigits: 1 }).format(bytes / 1024)} KB`;
      console.log(`${status}\t${path.basename(file)}\t${size(result.originalBytes)} → ${size(result.outputBytes)}\t${result.outputPath}`);
      if (s3) {
        try { const uploaded = await s3.upload(result); console.log(`S3\t${uploaded.location}`); }
        catch (error) { console.error(`${messages[language]['cli.s3Failed']} ${result.outputPath}: ${describe(error, language)}`); exitCode = 1; }
      }
    } catch (error) { console.error(`${path.basename(file)}: ${describe(error, language)}`); exitCode = 1; }
  }
  return exitCode;
}

void main().then(code => { process.exitCode = code; }).catch((error: unknown) => {
  console.error(error instanceof Error ? error.message : String(error));
  process.exitCode = 1;
});
