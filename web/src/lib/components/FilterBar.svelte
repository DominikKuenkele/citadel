<script lang="ts">
	import { getApiVenues } from '#lib/api/generated/client.ts';
	import type { VenueSuggestion } from '#lib/api/generated/model/index.ts';
	import DateField from '#lib/components/DateField.svelte';
	import Select from '#lib/components/Select.svelte';
	import { activeFilters, type Filters, type View } from '#lib/papers.ts';

	let {
		filters,
		withPeriod,
		defaultView = 'cards',
		onchange
	}: {
		filters: Filters;
		withPeriod: boolean;
		defaultView?: View;
		// Typing replaces the history entry, so going back skips half-typed searches.
		onchange: (next: Filters, options?: { replace?: boolean }) => void;
	} = $props();

	type Sort = NonNullable<Filters['sort']>;
	const sorts: [Sort, string][] = [
		['total', 'Total score'],
		['topic', 'Topic fit'],
		['text', 'Text match'],
		['recency', 'Recency'],
		['citations', 'Citations'],
		['authors', 'Author reputation'],
		['venue', 'Venue tier']
	];
	const periods: [number | undefined, string][] = [
		[undefined, 'All'],
		[7, '7 days'],
		[30, '30 days'],
		[365, '1 year']
	];

	let search = $state('');
	let venue = $state('');
	let suggestions: VenueSuggestion[] = $state([]);
	let open = $state(false);
	$effect.pre(() => {
		search = filters.q ?? '';
		venue = filters.venue ?? '';
	});

	function set(changes: Partial<Filters>, options?: { replace?: boolean }) {
		onchange({ ...filters, ...changes, page: undefined }, options);
	}

	let searchTimer: ReturnType<typeof setTimeout> | undefined;
	function typed() {
		clearTimeout(searchTimer);
		searchTimer = setTimeout(() => set({ q: search.trim() || undefined }, { replace: true }), 350);
	}

	let venueTimer: ReturnType<typeof setTimeout> | undefined;
	function typedVenue() {
		clearTimeout(venueTimer);
		const text = venue.trim();
		if (!text) {
			suggestions = [];
			if (filters.venue) set({ venue: undefined });
			return;
		}
		// A partly typed venue matches nothing, so it only suggests until one is picked.
		venueTimer = setTimeout(async () => {
			const response = await getApiVenues({ q: text });
			suggestions = response.status === 200 ? response.data : [];
		}, 200);
	}

	function pickVenue(key: string) {
		suggestions = [];
		venue = key;
		set({ venue: key });
	}

	const pill =
		'inline-flex items-center gap-1.5 rounded-lg bg-slate-100 px-2.5 py-1.5 text-xs dark:bg-slate-800';
	const bare =
		'border-0 bg-transparent p-0 text-xs text-slate-900 focus:outline-none dark:text-slate-100 dark:[color-scheme:dark]';
	const count = $derived(activeFilters(filters));
	const view = $derived(filters.view ?? defaultView);
	const showView = (next: View) =>
		onchange({ ...filters, view: next === defaultView ? undefined : next });
</script>

{#snippet segments(label: string, options: [string, string, boolean, () => void][])}
	<div
		class="inline-flex rounded-lg bg-slate-100 p-0.5 dark:bg-slate-800"
		role="radiogroup"
		aria-label={label}
	>
		{#each options as [key, text, checked, choose] (key)}
			<button
				type="button"
				role="radio"
				aria-checked={checked}
				onclick={choose}
				class={[
					'rounded-md px-2.5 py-1 text-xs font-medium transition-colors',
					checked
						? 'bg-white text-slate-900 shadow-sm dark:bg-slate-700 dark:text-slate-100'
						: 'text-slate-500 hover:text-slate-700 dark:text-slate-400 dark:hover:text-slate-200'
				]}>{text}</button
			>
		{/each}
	</div>
{/snippet}

<form
	onsubmit={(event) => {
		event.preventDefault();
		clearTimeout(searchTimer);
		set({ q: search.trim() || undefined });
	}}
	class="rounded-xl border border-slate-200 bg-white shadow-sm dark:border-slate-800 dark:bg-slate-900"
>
	<div class="flex items-center gap-2 pr-2">
		<label class="flex min-w-0 flex-1 items-center gap-2.5 pl-3.5">
			<svg
				viewBox="0 0 20 20"
				class="h-4 w-4 shrink-0 text-slate-400"
				fill="none"
				stroke="currentColor"
				stroke-width="2"
				aria-hidden="true"><circle cx="9" cy="9" r="6" /><path d="m14 14 4 4" /></svg
			>
			<input
				type="search"
				bind:value={search}
				oninput={typed}
				placeholder="Search title, abstract, authors…"
				aria-label="Search"
				class="w-full min-w-0 border-0 bg-transparent py-3 text-[15px] text-slate-900 placeholder:text-slate-400 focus:outline-none dark:text-slate-100 dark:placeholder:text-slate-500"
			/>
		</label>
		<button
			type="button"
			onclick={() => (open = !open)}
			aria-expanded={open}
			class="inline-flex shrink-0 items-center gap-1.5 rounded-lg bg-slate-100 px-2.5 py-1.5 text-xs font-medium text-slate-700 sm:hidden dark:bg-slate-800 dark:text-slate-200"
		>
			Filters
			{#if count > 0}<span class="text-blue-600 dark:text-blue-400">· {count}</span>{/if}
		</button>
	</div>
	<div
		class={[
			'flex-wrap items-center gap-2 border-t border-slate-100 px-2.5 py-2 sm:flex dark:border-slate-800',
			open ? 'flex' : 'hidden'
		]}
	>
		{#if withPeriod}
			{@render segments(
				'Period',
				periods.map(([days, text]) => [
					String(days),
					text,
					filters.days === days && (days !== undefined || (!filters.from && !filters.to)),
					() => set({ days, from: undefined, to: undefined })
				])
			)}
		{/if}
		<div class="{pill} relative">
			<DateField
				value={filters.from}
				placeholder="From"
				label="Published from"
				max={filters.to}
				onchange={(from) => set({ from, days: undefined })}
			/>
			<span class="text-slate-400">–</span>
			<DateField
				value={filters.to}
				placeholder="Until"
				label="Published until"
				min={filters.from}
				onchange={(to) => set({ to, days: undefined })}
			/>
		</div>
		<label class={pill}>
			<span class="text-slate-500 dark:text-slate-400">Venue</span>
			<input
				type="search"
				bind:value={venue}
				oninput={typedVenue}
				onkeydown={(e) => {
					if (e.key === 'Enter' && venue.trim()) {
						e.preventDefault();
						pickVenue(venue.trim());
					}
				}}
				placeholder="any"
				autocomplete="off"
				aria-label="Venue"
				class="{bare} w-28 placeholder:text-slate-400"
			/>
		</label>
		{#if filters.topic !== undefined}
			<label class={pill}>
				<span class="text-slate-500 dark:text-slate-400">Min. fit</span>
				<input
					type="number"
					step="0.01"
					min="0"
					max="1"
					placeholder="any"
					value={filters.min ?? ''}
					onchange={(e) =>
						set({ min: e.currentTarget.value === '' ? undefined : Number(e.currentTarget.value) })}
					class="{bare} w-14"
				/>
			</label>
		{/if}
		<div class="flex flex-wrap items-center gap-2 sm:ml-auto">
			<div class={pill}>
				<span class="text-slate-500 dark:text-slate-400">Sort</span>
				<Select
					value={filters.sort ?? 'total'}
					options={sorts}
					label="Sort by"
					onchange={(sort) => set({ sort })}
				/>
			</div>
			{@render segments('Sort direction', [
				['desc', '↓', (filters.dir ?? 'desc') === 'desc', () => set({ dir: 'desc' })],
				['asc', '↑', filters.dir === 'asc', () => set({ dir: 'asc' })]
			])}
			{@render segments('View', [
				['cards', 'Cards', view === 'cards', () => showView('cards')],
				['compact', 'Compact', view === 'compact', () => showView('compact')]
			])}
		</div>
	</div>
	{#if suggestions.length > 0}
		<ul class="max-h-72 overflow-y-auto border-t border-slate-100 py-1 dark:border-slate-800">
			{#each suggestions as s (s.venue)}
				<li>
					<button
						type="button"
						onclick={() => pickVenue(s.venue)}
						class="flex w-full items-baseline gap-2 px-3.5 py-1.5 text-left text-xs hover:bg-slate-50 dark:hover:bg-slate-800"
					>
						<span class="font-medium text-slate-900 dark:text-slate-100">{s.venue}</span>
						{#if s.example && s.example !== s.venue}<span
								class="min-w-0 text-slate-500 dark:text-slate-400">{s.example}</span
							>{/if}
						<span class="ml-auto shrink-0 text-slate-400 tabular-nums">{s.papers}</span>
					</button>
				</li>
			{/each}
		</ul>
	{/if}
</form>
