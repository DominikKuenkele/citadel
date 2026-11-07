<script lang="ts">
	import {
		getApiSettingsTiers,
		postApiSettingsTiersMerge,
		postApiSettingsTiersUnmerge,
		putApiSettingsTiers
	} from '#lib/api/generated/client.ts';
	import type {
		Tier,
		TierItem,
		TierTable,
		VenueAlias,
		VenueSource
	} from '#lib/api/generated/model/index.ts';
	import { ok } from '#lib/api/ok.ts';
	import Notice from '#lib/components/Notice.svelte';
	import Section from '#lib/components/Section.svelte';
	import Select from '#lib/components/Select.svelte';
	import { percent, tierLabel } from '#lib/format.ts';
	import { buttonClass, inputClass, smallInputClass } from '#lib/ui/styles.ts';

	let { initial }: { initial: TierTable } = $props();

	let table = $derived(initial);
	let search = $state('');
	let savedVenue: string | undefined = $state();
	let timer: ReturnType<typeof setTimeout> | undefined;

	const tiers = Object.keys(tierLabel) as Tier[];
	const scores = $derived(
		table.tierScores.map(({ tier, value }) => `${tierLabel[tier]} ${percent(value)}`).join(', ')
	);
	const sourceLabel: Record<VenueSource, string> = {
		semanticScholar: 'Semantic Scholar',
		openAlex: 'OpenAlex'
	};
	const filter = () => (search.trim() ? { q: search } : {});

	function typed() {
		clearTimeout(timer);
		timer = setTimeout(async () => {
			table = ok(await getApiSettingsTiers(filter()));
		}, 350);
	}

	async function setTier(row: TierItem, value: string) {
		const tier = value === '' ? undefined : (value as Tier);
		table = ok(await putApiSettingsTiers({ venue: row.venue, tier }, filter()));
		savedVenue = row.venue;
	}

	async function merge(event: SubmitEvent, venue: string) {
		event.preventDefault();
		const target = String(new FormData(event.currentTarget as HTMLFormElement).get('target'));
		table = ok(await postApiSettingsTiersMerge({ venue, target }, filter()));
	}

	async function unmerge({ source, sourceId }: VenueAlias) {
		table = ok(await postApiSettingsTiersUnmerge({ source, sourceId }, filter()));
	}
</script>

<Section
	label="Venue tiers"
	hint="Scores: {scores}. A venue without a tier counts as a workshop if it is in the ACL Anthology and as a preprint otherwise. Anthology venues go by their id, so ACL includes its short papers and demos. Other sources' names for a venue are learned from papers placed by more than one; where that doesn't work, mark a venue the same as another."
>
	<input
		type="search"
		bind:value={search}
		oninput={typed}
		aria-label="Filter venues"
		placeholder="Filter venues, e.g. findings or Neural Information"
		class="{inputClass} mb-3 w-full"
	/>
	<datalist id="merge-targets">
		{#each table.mergeTargets as target (target)}<option value={target}></option>{/each}
	</datalist>
	<Notice message={table.notice} />
	<!-- Sideways only on phones: scrolling would clip the tier menus, which are sheets there. -->
	<div class="max-md:overflow-x-auto" data-no-swipe>
		<table class="w-full text-sm">
			<thead>
				<tr class="text-left text-xs text-slate-500 dark:text-slate-400">
					<th class="py-1 font-medium">Venue</th>
					<th class="py-1 text-right font-medium">Papers</th>
					<th class="py-1 text-right font-medium">Tier</th>
				</tr>
			</thead>
			<tbody class="divide-y divide-slate-100 dark:divide-slate-800">
				{#each table.tiers as row (row.venue)}
					<tr>
						<td class="py-1.5 pr-2">
							<span class="font-medium">{row.venue}</span>
							{#if row.example && row.example !== row.venue}
								<span class="ml-2 text-xs text-slate-500 dark:text-slate-400"
									>{row.example.slice(0, 80)}</span
								>
							{/if}
							{#if row.aliases.length}
								<div
									class="mt-0.5 flex flex-wrap gap-x-3 text-xs text-slate-500 dark:text-slate-400"
								>
									{#each row.aliases as alias (alias.source + alias.sourceId)}
										<span class="inline-flex items-center gap-1">
											{sourceLabel[alias.source]}: {alias.name.slice(0, 60)}
											{#if alias.manual}
												<button
													type="button"
													title="Not the same venue"
													aria-label="{alias.name} is not the same venue"
													class="hover:text-red-600"
													onclick={() => unmerge(alias)}>×</button
												>
											{/if}
										</span>
									{/each}
								</div>
							{/if}
							{#if row.mergeable}
								<details class="mt-0.5 text-xs">
									<summary class="cursor-pointer text-slate-500 dark:text-slate-400"
										>Same as…</summary
									>
									<form onsubmit={(e) => merge(e, row.venue)} class="mt-1 flex gap-2">
										<input
											name="target"
											list="merge-targets"
											required
											aria-label="Venue {row.venue} is the same as"
											placeholder="Venue, e.g. emnlp"
											class={smallInputClass}
										/>
										<button type="submit" class="{buttonClass} px-2 py-1 text-xs">Merge</button>
									</form>
								</details>
							{/if}
						</td>
						<td class="py-1.5 pr-2 text-right align-top tabular-nums">{row.papers}</td>
						<td class="py-1.5 text-right align-top">
							<span class="inline-flex items-center gap-2">
								{#if savedVenue === row.venue}
									<span class="text-xs text-emerald-600 dark:text-emerald-400">Saved</span>
								{/if}
								<Select
									value={row.tier ?? ''}
									label="Tier of {row.venue}"
									boxed
									options={[
										['', `Default (${tierLabel[row.defaultTier]})`],
										...tiers.map((tier): [string, string] => [tier, tierLabel[tier]])
									]}
									onchange={(value) => setTier(row, value)}
								/>
							</span>
						</td>
					</tr>
				{/each}
			</tbody>
		</table>
	</div>
</Section>
