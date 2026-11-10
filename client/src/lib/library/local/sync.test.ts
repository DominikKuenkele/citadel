import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { SyncChanges, SyncedPaper } from '#lib/api/generated/model/index.ts';
import type { Queued } from './model.ts';

// The engine itself, with only what lies outside it faked: the files stay across a "restart",
// when the modules load anew.
const disk = vi.hoisted(() => new Map<string, unknown>());
const server = vi.hoisted(() => ({
	push: vi.fn(),
	pull: vi.fn(),
	upload: vi.fn(),
	remove: vi.fn()
}));
const { Unreachable } = vi.hoisted(() => ({ Unreachable: class extends Error {} }));
const pdfs = vi.hoisted(() => ({
	dropPdf: vi.fn(),
	keepPdfs: vi.fn(),
	loadPdfs: vi.fn(),
	pdfToUpload: vi.fn(),
	pdfUploaded: vi.fn()
}));

vi.mock('./files.ts', () => ({
	readJson: async (name: string) => disk.get(name),
	writeJson: async (name: string, value: unknown) => {
		disk.set(name, structuredClone(value));
	},
	removePartialFiles: async () => {}
}));
vi.mock('./pdfs.ts', () => pdfs);
vi.mock('#lib/app.ts', () => ({ Unreachable }));
vi.mock('#lib/report.ts', () => ({ reportError: () => {} }));
vi.mock('#lib/api/generated/client.ts', () => ({
	postApiSync: server.push,
	getApiSync: server.pull,
	putApiPapersPaperIdPdf: server.upload,
	deleteApiPapersPaperIdPdf: server.remove
}));

const synced = (paperId: number, starred = true): SyncedPaper => ({
	paper: {
		paperId,
		title: `Paper ${paperId}`,
		authors: [],
		abstract: '',
		publishedOn: '2026-01-01',
		datePrecision: 'day',
		tier: 'preprint',
		score: { total: 0.5, components: [] },
		entry: { starred, groups: [], hasPdf: false }
	}
});

const pulled = (changes: Partial<SyncChanges> = {}) => ({
	status: 200,
	data: { revision: 1, papers: [], removed: [], groups: [], ...changes }
});

const applied = (changes: unknown[], newGroups: unknown[] = []) => ({
	status: 200,
	data: { results: changes.map(() => ({ outcome: 'applied' })), newGroups }
});

async function start() {
	vi.resetModules();
	return import('./sync.svelte.ts');
}

type Engine = Awaited<ReturnType<typeof start>>;
const change = (engine: Engine, item: Queued) => engine.apply(() => item);
const ids = (library: { papers: SyncedPaper[] }) => library.papers.map((p) => p.paper.paperId);

beforeEach(() => {
	vi.stubGlobal('addEventListener', () => {});
	vi.stubGlobal('document', { addEventListener: () => {} });
	vi.stubGlobal('setInterval', () => 0);
	disk.clear();
	for (const fake of [...Object.values(server), ...Object.values(pdfs)]) fake.mockReset();
	server.pull.mockResolvedValue(pulled({ papers: [synced(1)] }));
	server.push.mockImplementation(async ({ changes }) => applied(changes));
});

describe('syncing', () => {
	it('pulls the library the first time, and has it the next', async () => {
		const engine = await start();
		expect(ids(await engine.currentOncePulled())).toEqual([1]);

		server.pull.mockRejectedValue(new Unreachable());
		const again = await start();
		expect(ids(await again.current())).toEqual([1]);
	});

	it('shows a change at once and keeps it while there is no server', async () => {
		server.pull.mockRejectedValue(new Unreachable());
		server.push.mockRejectedValue(new Unreachable());
		disk.set('library.json', { format: 2, revision: 1, papers: [synced(1, false)], groups: [] });
		const engine = await start();
		await engine.refresh();
		expect(engine.syncState.trouble).toBe('offline');

		const { entry } = await change(engine, { change: 'setStar', paperId: 1, starred: true });
		expect(entry?.starred).toBe(true);
		await engine.refresh();
		expect(engine.syncState.waiting).toBe(1);

		const restarted = await start();
		expect((await restarted.current()).papers[0]?.paper.entry?.starred).toBe(true);
		expect(restarted.syncState.waiting).toBe(1);
	});

	it('tells a server in trouble from no server', async () => {
		server.pull.mockResolvedValue({ status: 500, data: {} });
		const engine = await start();
		await engine.refresh();
		expect(engine.syncState.trouble).toBe('failing');
	});

	it('gives later changes the real id of a group, and tells the pages with it in place', async () => {
		const engine = await start();
		await engine.currentOncePulled();
		const seen: unknown[] = [];
		engine.on.newGroups = async (known) => {
			seen.push(
				known.get(-1),
				(await engine.current()).groups.map((g) => g.groupId)
			);
		};
		let finish: (answer: unknown) => void = () => {};
		server.push.mockImplementationOnce(() => new Promise((resolve) => (finish = resolve)));
		server.pull.mockResolvedValue(pulled());

		await change(engine, { change: 'createGroup', groupId: -1, name: 'New' });
		const syncing = engine.refresh();
		await vi.waitFor(() => expect(server.push).toHaveBeenCalledOnce());
		// While the group is on its way, a paper joins it under the temporary id.
		await change(engine, { change: 'joinGroup', paperId: 1, groupId: -1 });
		finish(applied([{}], [{ temporary: -1, groupId: 42 }]));
		await syncing;
		await engine.refresh();

		expect(seen).toEqual([42, [42]]);
		expect(server.push.mock.calls[1]?.[0].changes).toEqual([
			{ change: 'joinGroup', paperId: 1, groupId: 42 }
		]);
	});

	it('shows what the server refused, and takes it back', async () => {
		server.pull.mockResolvedValue(pulled({ papers: [synced(1, false)] }));
		const engine = await start();
		await engine.currentOncePulled();
		server.push.mockResolvedValue({
			status: 200,
			data: { results: [{ outcome: 'refused', reason: 'No.' }], newGroups: [] }
		});

		await change(engine, { change: 'setStar', paperId: 1, starred: true });
		await engine.refresh();

		expect(engine.syncState.refused).toEqual(['No.']);
		expect(engine.syncState.waiting).toBe(0);
		expect((await engine.current()).papers[0]?.paper.entry?.starred).toBe(false);
	});

	it('keeps what the server took in view when the pull after it fails', async () => {
		server.pull.mockResolvedValue(pulled({ papers: [synced(1, false)] }));
		const engine = await start();
		await engine.currentOncePulled();
		await change(engine, { change: 'setStar', paperId: 1, starred: true });
		server.pull.mockRejectedValue(new Unreachable());
		await engine.refresh();
		expect(engine.syncState.waiting).toBe(0);

		const restarted = await start();
		expect((await restarted.current()).papers[0]?.paper.entry?.starred).toBe(true);
	});

	it('waits for a sync that starts after what it asks for', async () => {
		const engine = await start();
		await engine.currentOncePulled();
		let finish: (answer: unknown) => void = () => {};
		server.pull.mockImplementationOnce(() => new Promise((resolve) => (finish = resolve)));

		const under = engine.refresh();
		await vi.waitFor(() => expect(server.pull).toHaveBeenCalledTimes(2));
		await change(engine, { change: 'setStar', paperId: 1, starred: false });
		let done = false;
		const later = engine.refresh().then(() => (done = true));
		finish(pulled({ papers: [synced(1)] }));
		await under;
		await later;

		expect(done).toBe(true);
		expect(server.push).toHaveBeenCalledOnce();
	});

	it('pulls anew what an older version of the app stored, but keeps its changes', async () => {
		disk.set('library.json', { format: 0, revision: 9, papers: [synced(7)], groups: [] });
		disk.set('queue.json', [{ change: 'setStar', paperId: 1, starred: false }]);
		const engine = await start();
		await engine.currentOncePulled();

		expect(server.pull).toHaveBeenCalledWith({ since: 0 });
		expect(ids(await engine.current())).not.toContain(7);
		expect(server.push).toHaveBeenCalledOnce();
	});

	it('drops a PDF the server refused, so that its own copy comes back', async () => {
		pdfs.pdfToUpload.mockResolvedValue(new Blob(['pdf']));
		server.upload.mockResolvedValue({
			status: 200,
			data: { outcome: 'refused', reason: 'Too large.' }
		});
		const engine = await start();
		await engine.currentOncePulled();

		await change(engine, { change: 'linkPdf', paperId: 1 });
		await engine.refresh();

		expect(pdfs.dropPdf).toHaveBeenCalledWith(1);
		expect(engine.syncState.refused).toEqual(['Too large.']);
	});
});
