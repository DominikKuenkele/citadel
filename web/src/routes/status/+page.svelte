<script lang="ts">
	import PageHeader from '#lib/components/PageHeader.svelte';
	import ProgressBar from '#lib/components/ProgressBar.svelte';
	import Section from '#lib/components/Section.svelte';
	import { countLabel, dateTimeLabel, publishedLabel } from '#lib/format.ts';
	import type { PageProps } from './$types';

	let { data }: PageProps = $props();

	const status = $derived(data.status);
	const workers: [string, string, string][] = [
		['arxiv', 'arXiv harvest', 'hourly, the last three days'],
		['anthology', 'Anthology', 'checked hourly, imported when the dump changed, at most daily'],
		['venues', 'Venue harvest', 'hourly, each venue once a day'],
		['venue-aliases', 'Venue aliases', 'daily, learned from papers placed by more than one source'],
		['file-cleanup', 'File cleanup', 'daily, stored files no PDF refers to any more'],
		['embeddings', 'Embedding', 'continuously, newest papers first'],
		['enrichment', 'Semantic Scholar lookup', 'continuously, unknown papers again a day later'],
		[
			'openalex',
			'OpenAlex lookup',
			'continuously, found papers again after a week, unknown ones after a day'
		],
		['citations', 'Citation refresh', 'continuously, each paper once a day']
	];

	function runState(stage: string): string {
		const run = status.runs.find((r) => r.stage === stage);
		if (!run) return 'never ran';
		const at = dateTimeLabel(run.finishedAt);
		return run.failure ? `failed ${at}: ${run.failure}` : `completed ${at}`;
	}

	const latest = (day: string | undefined) =>
		day ? `, latest from ${publishedLabel(day, 'day')}` : '';

	const [done, soon, later, none] = [
		'bg-emerald-500',
		'bg-sky-500',
		'bg-amber-400',
		'bg-slate-300 dark:bg-slate-600'
	] as const;
</script>

{#snippet row(label: string, value: string)}
	<tr>
		<td class="py-1.5 pr-3 align-top font-medium">{label}</td>
		<td class="py-1.5 text-slate-500 dark:text-slate-400">{value}</td>
	</tr>
{/snippet}

<PageHeader
	title="Status"
	description="What the background work last did, and how far the papers are embedded and enriched."
/>

<div class="mt-4 space-y-4">
	<Section
		label="Background work"
		hint="Each kind of work runs on its own, so one that fails doesn't hold up the others."
	>
		<table class="w-full text-sm">
			<tbody class="divide-y divide-slate-100 dark:divide-slate-800">
				{#each workers as [stage, label, rhythm] (stage)}
					{@render row(label, `${runState(stage)} · ${rhythm}`)}
				{/each}
			</tbody>
		</table>
	</Section>

	<Section label="Papers">
		{#if status.importLimit !== undefined}
			<p class="mb-2 text-sm text-amber-600 dark:text-amber-400">
				Imports are limited to the newest {countLabel(status.importLimit)} papers per source and run (IMPORT_LIMIT).
			</p>
		{/if}
		<table class="w-full text-sm">
			<tbody class="divide-y divide-slate-100 dark:divide-slate-800">
				{@render row('arXiv cs.CL', countLabel(status.fromArxiv) + latest(status.latestArxiv))}
				{@render row(
					'ACL Anthology',
					countLabel(status.fromAnthology) + latest(status.latestAnthology)
				)}
				{@render row(
					'Venues only',
					`${countLabel(status.fromVenuesOnly)}, from Semantic Scholar's venue search`
				)}
				{@render row(
					'All',
					`${countLabel(status.papers)}, a paper on arXiv and in the Anthology counts once`
				)}
			</tbody>
		</table>
	</Section>

	<Section
		label="Enrichment"
		hint="Each bar is all papers, split by where they stand in that process."
	>
		<div class="space-y-4">
			<ProgressBar
				title="Ready to rank"
				total={status.papers}
				segments={[
					[status.readiness.ready, 'embedded and known to Semantic Scholar or OpenAlex', done],
					[status.readiness.embeddedOnly, 'embedded, no citations or author data yet', later],
					[status.readiness.knownOnly, 'known to a source, not embedded yet', soon],
					[status.readiness.neither, 'neither yet', none]
				]}
			/>
			<hr class="border-slate-200 dark:border-slate-800" />
			<ProgressBar
				title={status.model
					? `Embedding with ${status.model}`
					: 'Embedding, embedder not reachable'}
				total={status.papers}
				segments={[
					[status.embedding.done, 'embedded', done],
					[status.embedding.due, 'to embed, or embedded with another model', soon]
				]}
			/>
			<ProgressBar
				title="Semantic Scholar"
				total={status.papers}
				segments={[
					[status.semanticScholar.done, 'found', done],
					[status.semanticScholar.retryLater, 'not found, asked again within a day', later],
					[status.semanticScholar.due, 'to look up', soon]
				]}
			/>
			<ProgressBar
				title="OpenAlex"
				total={status.papers}
				segments={[
					[status.openAlex.done, 'found', done],
					[status.openAlex.retryLater, 'not found, asked again within a day', later],
					[status.openAlex.due, 'to look up', soon],
					[status.openAlex.notApplicable, 'no arXiv id or DOI to look it up by', none]
				]}
			/>
			<ProgressBar
				title="Citations from Semantic Scholar"
				total={status.papers}
				segments={[
					[status.citations.done, 'refreshed within a day', done],
					[status.citations.due, 'to refresh', soon],
					[status.citations.notApplicable, 'not known to Semantic Scholar', none]
				]}
			/>
		</div>
	</Section>

	<Section label="Included venues">
		<table class="w-full text-sm">
			<tbody class="divide-y divide-slate-100 dark:divide-slate-800">
				{#each status.venues as venue (venue.name)}
					{@render row(
						venue.name,
						`${countLabel(venue.papers)} papers, ${venue.harvestedAt ? `harvested ${dateTimeLabel(venue.harvestedAt)}` : 'waiting for the first harvest'}`
					)}
				{:else}
					<tr>
						<td class="text-sm text-slate-500 dark:text-slate-400">
							No venues included; add them in Settings.
						</td>
					</tr>
				{/each}
			</tbody>
		</table>
	</Section>
</div>
