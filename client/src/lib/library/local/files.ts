import { invoke } from '@tauri-apps/api/core';

export async function readBytes(name: string): Promise<Uint8Array | undefined> {
	const content = new Uint8Array(await invoke<ArrayBuffer>('read_file', { name }));
	return content.length > 0 ? content : undefined;
}

const partSize = 512 * 1024;

export async function writeBytes(name: string, content: Uint8Array): Promise<void> {
	for (let at = 0; at < content.length; at += partSize) {
		const part = Array.from(content.subarray(at, at + partSize));
		await invoke('write_part', { name, part, first: at === 0 });
	}
	await invoke('finish_file', { name });
}

export const removeFile = (name: string) => invoke<void>('remove_file', { name });

export const removePartialFiles = () => invoke<void>('remove_partial_files');

export const removeAllFiles = () => invoke<void>('remove_all_files');

export const readingCopy = (name: string, title: string) =>
	invoke<string | null>('reading_copy', { name, title });

export async function readJson<T>(name: string): Promise<T | undefined> {
	const content = await readBytes(name);
	if (!content) return undefined;
	try {
		return JSON.parse(new TextDecoder().decode(content));
	} catch {
		// As good as gone: a library comes anew with the next pull.
		return undefined;
	}
}

let writes: Promise<unknown> = Promise.resolve();

// One after the other, so that the last version is the one that stays.
export function writeJson(name: string, value: unknown): Promise<void> {
	const content = new TextEncoder().encode(JSON.stringify(value));
	const write = () => writeBytes(name, content);
	const done = writes.then(write, write);
	writes = done;
	return done;
}
