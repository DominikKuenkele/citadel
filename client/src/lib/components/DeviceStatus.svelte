<script lang="ts">
	import { countLabel, dateTimeLabel } from '#lib/format.ts';
	import { pdfState } from '#lib/library/local/pdfs.svelte.ts';
	import { current, syncState } from '#lib/library/local/sync.svelte.ts';
	import ProgressBar from './ProgressBar.svelte';
	import Section from './Section.svelte';

	// Loads the library kept here, should nothing have asked for it yet.
	current().catch(() => {});

	const failed = $derived(new Set(pdfState.failed));
	const downloading = $derived(
		pdfState.missing.find((m) => m.paperId === pdfState.downloading)?.title
	);
	const sync = $derived(
		syncState.trouble === 'offline'
			? 'offline'
			: syncState.trouble === 'failing'
				? "can't sync right now"
				: syncState.lastSynced
					? `synced ${dateTimeLabel(syncState.lastSynced.toISOString())}`
					: 'not synced yet since the app started'
	);
</script>

{#snippet row(label: string, value: string)}
	<tr>
		<td class="py-1.5 pr-3 align-top font-medium">{label}</td>
		<td class="py-1.5 [overflow-wrap:anywhere] text-muted">{value}</td>
	</tr>
{/snippet}

<Section
	label="This device"
	hint="The library and its PDFs, kept here for when there's no connection."
>
	<table class="mb-4 w-full text-sm">
		<tbody class="divide-y divide-hair">
			{@render row('Library', sync)}
			{@render row(
				'Changes to send',
				syncState.waiting > 0 ? countLabel(syncState.waiting) : 'none'
			)}
		</tbody>
	</table>
	<ProgressBar
		title="PDFs"
		total={pdfState.wanted}
		segments={[
			[pdfState.wanted - pdfState.missing.length, 'on the device', 'bg-emerald-500'],
			[pdfState.missing.length - failed.size, 'to download', 'bg-sky-500'],
			[failed.size, "the server didn't hand out", 'bg-amber-400']
		]}
	/>
	{#if downloading}
		<p class="mt-2 text-xs text-muted">Downloading “{downloading}”</p>
	{/if}
	{#if pdfState.missing.length > 0}
		<details class="mt-2 text-sm">
			<summary class="cursor-pointer text-muted">Not on the device yet</summary>
			<ul class="mt-1 space-y-1">
				{#each pdfState.missing as { paperId, title } (paperId)}
					<li class="[overflow-wrap:anywhere]">
						{title}{#if failed.has(paperId)}<span class="text-amber-600 dark:text-amber-400">
								· the server didn't hand it out</span
							>{/if}
					</li>
				{/each}
			</ul>
		</details>
	{/if}
</Section>
