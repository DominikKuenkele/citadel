<script lang="ts">
	import type { WorkerItem } from '#lib/api/generated/model/index.ts';
	import ProgressBar from '#lib/components/ProgressBar.svelte';
	import Section from '#lib/components/Section.svelte';
	import { isApp } from '#lib/app.ts';
	import { countLabel, dateTimeLabel, publishedLabel } from '#lib/format.ts';
	import type { PageProps } from './$types';

	let { data }: PageProps = $props();

	const status = $derived(data.status);
	function runState({ finishedAt, failure }: WorkerItem): string {
		if (!finishedAt) return 'never ran';
		const at = dateTimeLabel(finishedAt);
		return failure ? `failed ${at}: ${failure}` : `completed ${at}`;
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
		<td class="py-1.5 [overflow-wrap:anywhere] text-muted">{value}</td>
	</tr>
{/snippet}

<svelte:head><title>Status · Citadel</title></svelte:head>

<div class="space-y-4">
	{#if isApp}
		{#await import('#lib/components/DeviceStatus.svelte') then { default: DeviceStatus }}
			<DeviceStatus />
		{/await}
	{/if}
	{#if !status}
		<p class="text-center text-sm text-muted">The server's status needs a connection.</p>
	{:else}
		<Section
			label="Background work"
			hint="Each kind of work runs on its own, so one that fails doesn't hold up the others."
		>
			<table class="w-full text-sm">
				<tbody class="divide-y divide-hair">
					{#each status.workers as worker (worker.stage)}
						{@render row(worker.label, `${runState(worker)} · ${worker.rhythm}`)}
					{/each}
				</tbody>
			</table>
		</Section>

		<Section label="Papers">
			{#if status.importLimit !== undefined}
				<p class="mb-2 text-sm text-amber-600 dark:text-amber-400">
					Imports are limited to the newest {countLabel(status.importLimit)} papers per source and run
					(IMPORT_LIMIT).
				</p>
			{/if}
			<table class="w-full text-sm">
				<tbody class="divide-y divide-hair">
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
				<hr class="border-line" />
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
						[status.citations.done, 'refreshed, not due yet', done],
						[status.citations.due, 'to refresh', soon],
						[status.citations.notApplicable, 'not known to Semantic Scholar', none]
					]}
				/>
			</div>
		</Section>

		<Section label="Included venues">
			<table class="w-full text-sm">
				<tbody class="divide-y divide-hair">
					{#each status.venues as venue (venue.name)}
						{@render row(
							venue.name,
							`${countLabel(venue.papers)} papers, ${venue.harvestedAt ? `harvested ${dateTimeLabel(venue.harvestedAt)}` : 'waiting for the first harvest'}`
						)}
					{:else}
						<tr>
							<td class="text-sm text-muted"> No venues included; add them in Settings. </td>
						</tr>
					{/each}
				</tbody>
			</table>
		</Section>
	{/if}
</div>
