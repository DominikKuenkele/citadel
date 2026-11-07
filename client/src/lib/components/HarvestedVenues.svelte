<script lang="ts">
	import {
		postApiSettingsVenues,
		postApiSettingsVenuesExclude,
		postApiSettingsVenuesInclude
	} from '#lib/api/generated/client.ts';
	import type { VenueItem, VenuesState } from '#lib/api/generated/model/index.ts';
	import { ok } from '#lib/api/ok.ts';
	import Notice from '#lib/components/Notice.svelte';
	import Section from '#lib/components/Section.svelte';
	import { dateTimeLabel } from '#lib/format.ts';
	import { buttonClass, inputClass } from '#lib/ui/styles.ts';

	let { initial }: { initial: VenuesState } = $props();

	let current = $derived(initial);

	async function add(event: SubmitEvent) {
		event.preventDefault();
		const form = event.currentTarget as HTMLFormElement;
		current = ok(await postApiSettingsVenues({ name: String(new FormData(form).get('name')) }));
		form.reset();
	}

	async function toggle({ name, included }: VenueItem) {
		const change = included ? postApiSettingsVenuesExclude : postApiSettingsVenuesInclude;
		current = ok(await change({ name }));
	}
</script>

<Section
	label="Venues"
	hint="arXiv cs.CL and the ACL Anthology are always imported. Included venues add their papers from Semantic Scholar, all years once and then daily."
>
	<Notice message={current.notice} />
	<form onsubmit={add} class="mb-3 flex flex-col gap-2 sm:flex-row">
		<input
			name="name"
			required
			aria-label="Add a venue"
			placeholder="Add a venue by name or abbreviation, e.g. ICASSP"
			class="{inputClass} flex-1"
		/>
		<button type="submit" class={buttonClass}>Add venue</button>
	</form>
	<table class="w-full text-sm">
		<thead>
			<tr class="text-left text-xs text-slate-500 dark:text-slate-400">
				<th class="py-1 font-medium">Venue</th>
				<th class="py-1 text-right font-medium">Your papers</th>
				<th class="py-1 font-medium"></th>
			</tr>
		</thead>
		<tbody class="divide-y divide-slate-100 dark:divide-slate-800">
			{#each current.venues as venue (venue.name)}
				<tr>
					<td class="py-1.5 pr-2">
						{venue.name}
						{#if venue.mostlyViaAnthology}
							<span class="ml-2 text-xs text-slate-500 dark:text-slate-400"
								>mostly via the Anthology</span
							>
						{/if}
						{#if venue.harvestedAt}
							<span class="ml-2 text-xs text-slate-500 dark:text-slate-400"
								>harvested {dateTimeLabel(venue.harvestedAt)}</span
							>
						{:else if venue.included}
							<span class="ml-2 text-xs text-amber-600 dark:text-amber-400"
								>waiting for the next run</span
							>
						{/if}
					</td>
					<td class="py-1.5 pr-2 text-right tabular-nums">{venue.papers}</td>
					<td class="py-1.5 text-right">
						<button
							type="button"
							onclick={() => toggle(venue)}
							class={[
								'rounded border px-2.5 py-1 text-xs',
								venue.included
									? 'border-blue-200 bg-blue-50 text-blue-600 dark:border-blue-800 dark:bg-blue-950 dark:text-blue-300'
									: 'border-slate-300 dark:border-slate-700 bg-white dark:bg-slate-900 text-slate-500 dark:text-slate-400 hover:bg-slate-50 dark:hover:bg-slate-800'
							]}>{venue.included ? '✓ Included' : 'Include'}</button
						>
					</td>
				</tr>
			{/each}
		</tbody>
	</table>
</Section>
