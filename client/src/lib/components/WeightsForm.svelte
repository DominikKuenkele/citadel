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
	hint="The total is the weighted mean of the components, so only the ratio between weights matters. A weight of 0 turns a component off. Citations count per year, the newer of two papers cited at the same rate higher; the date filters show what is new."
>
	<form onsubmit={save} oninput={() => (saved = false)}>
		{#each fields as [key, label] (key)}
			<div
				class="flex flex-col gap-2 border-b border-hair py-2 sm:flex-row sm:items-center sm:gap-3"
			>
				<span class="text-sm text-body sm:min-w-[90px]">{label}</span>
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
