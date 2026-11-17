import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { SyncedPaper } from '#lib/api/generated/model/index.ts';

const disk = vi.hoisted(() => new Map<string, unknown>());
const { Unreachable } = vi.hoisted(() => ({ Unreachable: class extends Error {} }));
const toasts = vi.hoisted(() => [] as string[]);
const opened = vi.hoisted(() => [] as string[]);

vi.mock('./files.ts', () => ({
	readJson: async (name: string) => disk.get(name),
	writeJson: async (name: string, value: unknown) => {
		disk.set(name, structuredClone(value));
	},
	readBytes: async (name: string) => disk.get(name),
	writeBytes: async (name: string, content: Uint8Array) => {
		disk.set(name, content);
	},
	removeFile: async (name: string) => {
		disk.delete(name);
	},
	readingCopy: async (name: string) => (disk.has(name) ? `/copies/${name}` : null)
}));
vi.mock('#lib/app.ts', () => ({ Unreachable }));
vi.mock('#lib/ui/toast.svelte.ts', () => ({ showToast: (text: string) => toasts.push(text) }));
vi.mock('#lib/api/generated/client.ts', () => ({
	getGetApiPapersPaperIdPdfUrl: (paperId: number) => `/api/papers/${paperId}/pdf`
}));

const withPdf = (paperId: number, pdf: string | null = 'v1'): SyncedPaper => ({
	paper: {
		paperId,
		title: `Paper ${paperId}`,
		authors: [],
		abstract: '',
		publishedOn: '2026-01-01',
		datePrecision: 'day',
		tier: 'preprint',
		score: { total: 0.5, components: [] },
		entry: { starred: false, groups: [], hasPdf: pdf !== null }
	},
	...(pdf ? { pdf } : {})
});

const fetched = vi.fn();

async function start() {
	vi.resetModules();
	return import('./pdfs.svelte.ts');
}

beforeEach(() => {
	disk.clear();
	toasts.length = 0;
	opened.length = 0;
	fetched.mockReset();
	fetched.mockImplementation(async () => new Response(new Uint8Array([1, 2, 3])));
	vi.stubGlobal('fetch', fetched);
	vi.stubGlobal('window', { citadelAndroid: { openPdf: (path: string) => opened.push(path) } });
});

describe('PDFs on the device', () => {
	it('shows what is missing from the stored library, before any sync', async () => {
		disk.set('pdfs.json', { 1: 'v1' });
		const pdfs = await start();
		await pdfs.loadPdfs([withPdf(1), withPdf(2), withPdf(3, null)], []);
		expect(pdfs.pdfState.wanted).toBe(2);
		expect(pdfs.pdfState.missing.map((m) => m.paperId)).toEqual([2]);
	});

	it('counts one the server refuses as failed, and keeps it missing', async () => {
		fetched.mockImplementation(async () => new Response(null, { status: 404 }));
		const pdfs = await start();
		await pdfs.loadPdfs([], []);
		await pdfs.keepPdfs([withPdf(1)]);
		expect(pdfs.pdfState.missing.map((m) => m.paperId)).toEqual([1]);
		expect(pdfs.pdfState.failed).toEqual([1]);
	});

	it('downloads one not on the device yet when opened, once even while the sync wants it', async () => {
		const pdfs = await start();
		await pdfs.loadPdfs([withPdf(1)], []);
		await Promise.all([pdfs.keepPdfs([withPdf(1)]), pdfs.openPdf(1, 'Paper 1', 'v1')]);
		expect(fetched).toHaveBeenCalledTimes(1);
		expect(opened).toEqual(['/copies/paper-1.pdf']);
		expect(pdfs.pdfState.missing).toEqual([]);
	});

	it('says so when one not on the device is opened without a connection', async () => {
		fetched.mockRejectedValue(new Unreachable());
		const pdfs = await start();
		await pdfs.loadPdfs([withPdf(1)], []);
		await pdfs.openPdf(1, 'Paper 1', 'v1');
		expect(opened).toEqual([]);
		expect(toasts.at(-1)).toBe("This PDF isn't on the device yet, and there's no connection.");
	});
});
