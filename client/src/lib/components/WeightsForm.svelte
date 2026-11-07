<script lang="ts">
	import { untrack } from 'svelte';
	import { putApiSettingsWeights } from '#lib/api/generated/client.ts';
	import type { RankingWeights } from '#lib/api/generated/model/index.ts';
	import { ok } from '#lib/api/ok.ts';
	import Section from '#lib/components/Section.svelte';
	import { primaryButtonClass, smallInputClass } from '#lib/ui/styles.ts';

	let { weights }: { weights: RankingWeights } = $props();

	const fields: [keyof RankingWeights, string][] = [
		['topic', 'Topic fit'],
		['recency', 'Recency'],
		['citations', 'Citations'],
		['authors', 'Author reputation'],
		['venue', 'Venue tier']
	];

	let values = $state(untrack(() => ({ ...weights })));
	let saved = $state(false);

	async function save(event: SubmitEvent) {
		event.preventDefault();
		values = ok(await putApiSettingsWeights(values));
		saved = true;
	}
</script>

<Section
	label="Ranking weights"
	hint="The total is the weighted mean of the components, so only the ratio between weights matters. A weight of 0 turns a component off."
>
	<form onsubmit={save} oninput={() => (saved = false)}>
		{#each fields as [key, label] (key)}
			<div
				class="flex flex-col gap-2 border-b border-slate-100 py-2 sm:flex-row sm:items-center sm:gap-3 dark:border-slate-800"
			>
				<span class="text-sm text-slate-700 sm:min-w-[90px] dark:text-slate-300">{label}</span>
				<input
					type="range"
					min="0"
					max="1"
					step="0.01"
					aria-label="{label} slider"
					bind:value={values[key]}
					class="w-full flex-1 accent-blue-600"
				/>
				<input
					type="number"
					min="0"
					max="1"
					step="0.01"
					aria-label={label}
					bind:value={values[key]}
					class="{smallInputClass} w-20"
				/>
			</div>
		{/each}
		<div class="mt-3 flex items-center justify-end gap-3">
			{#if saved}<span class="text-sm text-emerald-600 dark:text-emerald-400">Saved</span>{/if}
			<button type="submit" class={primaryButtonClass}>Save weights</button>
		</div>
	</form>
</Section>
