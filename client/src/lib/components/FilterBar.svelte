<script lang="ts">
	import { beforeNavigate } from '$app/navigation';
	import { onDestroy } from 'svelte';
	import type { VenueSuggestion } from '#lib/api/generated/model/index.ts';
	import DateField from '#lib/components/DateField.svelte';
	import Select from '#lib/components/Select.svelte';
	import type { Matching, Sort } from '#lib/library/types.ts';
	import type { Filters, View } from '#lib/papers.ts';

	let {
		filters,
		withPeriod,
		withStatus = false,
		defaultView = 'cards',
		sortable,
		matchings,
		suggestVenues,
		onchange
	}: {
		filters: Filters;
		withPeriod: boolean;
		// The library's own filters.
		withStatus?: boolean;
		defaultView?: View;
		sortable: Sort[];
		matchings: Matching[];
		suggestVenues: (query: string) => Promise<VenueSuggestion[]>;
		// Typing replaces the history entry, so going back skips half-typed searches.
		onchange: (next: Filters, options?: { replace?: boolean }) => void;
	} = $props();

	const sortLabels: [Sort, string][] = [
		['total', 'Total score'],
		['topic', 'Topic fit'],
		['text', 'Text match'],
		['recency', 'Recency'],
		['citations', 'Citations'],
		['authors', 'Author reputation'],
		['venue', 'Venue tier']
	];
	// Ordering by what isn't asked for says nothing; one already set stays readable.
	const sorts = $derived(
		sortLabels.filter(
			([sort]) =>
				sort === filters.sort ||
				(sortable.includes(sort) &&
					(sort !== 'topic' || filters.topic !== undefined) &&
					(sort !== 'text' || filters.q !== undefined))
		)
	);
	const matchingLabels: [Matching, string, string][] = [
		['words', 'Words', 'Search title, abstract, authors…'],
		['meaning', 'Meaning', 'Describe an idea…'],
		['fulltext', 'Full text', 'Words in your PDFs…']
	];
	const offered = $derived(matchingLabels.filter(([m]) => matchings.includes(m)));
	// One a list doesn't offer, as from a link opened in an app, searches by words there.
	const matching = $derived(
		filters.match && matchings.includes(filters.match) ? filters.match : 'words'
	);
	const statuses: [NonNullable<Filters['shelf']>, string][] = [
		['library', 'Any'],
		['reading-list', 'Reading list'],
		['read', 'Read']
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
	// Compared by value, so that a newer keystroke isn't overwritten by the filters catching up.
	const q = $derived(filters.q ?? '');
	const venueFilter = $derived(filters.venue ?? '');
	$effect.pre(() => {
		search = q;
	});
	$effect.pre(() => {
		venue = venueFilter;
	});

	let untilOpen = $state(false);

	// A range is picked in one go, and without its start there is no range.
	function pickFrom(from: string | undefined) {
		const hadEnd = filters.to !== undefined;
		set({ from, days: undefined, ...(from ? {} : { to: undefined }) });
		if (from && !hadEnd) untilOpen = true;
	}

	function set(changes: Partial<Filters>, options?: { replace?: boolean }) {
		onchange({ ...filters, ...changes }, options);
	}

	let searchTimer: ReturnType<typeof setTimeout> | undefined;
	let venueTimer: ReturnType<typeof setTimeout> | undefined;
	// Whatever was typed last in the page left behind stays there. Dropped as soon as leaving
	// starts: the page stays until the next one has loaded, and a search applied meanwhile would
	// take the user back.
	beforeNavigate(({ from, to }) => {
		if (to?.route.id !== from?.route.id) clearTimeout(searchTimer);
	});
	onDestroy(() => {
		clearTimeout(searchTimer);
		clearTimeout(venueTimer);
	});

	function typed() {
		clearTimeout(searchTimer);
		searchTimer = setTimeout(() => set({ q: search.trim() || undefined }, { replace: true }), 350);
	}

	// The latest asking; an answer to any earlier one is out of date.
	let asked = 0;

	function suggest(text: string) {
		const asking = ++asked;
		clearTimeout(venueTimer);
		if (!text) {
			suggestions = [];
			return;
		}
		// A partly typed venue matches nothing, so it only suggests until one is picked.
		venueTimer = setTimeout(async () => {
			const found = await suggestVenues(text).catch(() => []);
			if (asking === asked) suggestions = found;
		}, 200);
	}

	function typedVenue() {
		const text = venue.trim();
		suggest(text);
		if (!text && filters.venue) set({ venue: undefined });
	}

	function pickVenue(key: string) {
		suggest('');
		venue = key;
		set({ venue: key });
	}

	const pill =
		'inline-flex items-center gap-1.5 rounded-lg bg-sunken px-2.5 py-1.5 text-xs max-md:px-3 max-md:py-2.5';
	const bare =
		'border-0 bg-transparent p-0 text-xs text-ink focus:outline-none dark:[color-scheme:dark]';
	const view = $derived(filters.view ?? defaultView);
	const showView = (next: View) =>
		onchange({ ...filters, view: next === defaultView ? undefined : next });
</script>

{#snippet segments(label: string, options: [string, string, boolean, () => void][])}
	<div class="inline-flex rounded-lg bg-sunken p-0.5" role="radiogroup" aria-label={label}>
		{#each options as [key, text, checked, choose] (key)}
			<button
				type="button"
				role="radio"
				aria-checked={checked}
				onclick={choose}
				class={[
					'rounded-md px-2.5 py-1 text-xs font-medium transition-colors max-md:px-3 max-md:py-2',
					checked ? 'bg-white text-ink shadow-sm dark:bg-slate-700' : 'text-muted hover:text-strong'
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
	class="rounded-xl border border-line bg-surface shadow-sm"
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
				placeholder={matchingLabels.find(([m]) => m === matching)?.[2]}
				aria-label="Search"
				class="w-full min-w-0 border-0 bg-transparent py-3 text-[15px] text-ink placeholder:text-slate-400 focus:outline-none dark:placeholder:text-slate-500"
			/>
		</label>
		{#if offered.length > 1}
			<div class={pill}>
				<span class="text-muted">By</span>
				<Select
					value={matching}
					options={offered.map(([m, label]) => [m, label] as [Matching, string])}
					label="Match by"
					onchange={(match) => set({ match: match === 'words' ? undefined : match })}
				/>
			</div>
		{/if}
	</div>
	<div class="flex flex-wrap items-center gap-2 border-t border-hair px-2.5 py-2">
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
				onchange={pickFrom}
			/>
			<span class="text-slate-400">–</span>
			<DateField
				value={filters.to}
				placeholder="Until"
				label="Published until"
				min={filters.from}
				skip="No end date"
				bind:open={untilOpen}
				onchange={(to) => set({ to, days: undefined })}
			/>
		</div>
		{#if withStatus}
			<div class={pill}>
				<span class="text-muted">Status</span>
				<Select
					value={filters.shelf ?? 'library'}
					options={statuses}
					label="Status"
					onchange={(shelf) => set({ shelf: shelf === 'library' ? undefined : shelf })}
				/>
			</div>
			<button
				type="button"
				aria-pressed={filters.starred ?? false}
				aria-label="Only starred papers"
				title="Only starred papers"
				onclick={() => set({ starred: filters.starred ? undefined : true })}
				class={[pill, filters.starred && 'text-amber-600 dark:text-amber-300']}
			>
				<svg
					viewBox="0 0 20 20"
					class="h-3.5 w-3.5"
					fill={filters.starred ? 'currentColor' : 'none'}
					stroke="currentColor"
					stroke-width="1.8"
					stroke-linejoin="round"
					aria-hidden="true"
					><path
						d="M10 2.2l2.4 4.9 5.4.8-3.9 3.8.9 5.4-4.8-2.6-4.8 2.6.9-5.4-3.9-3.8 5.4-.8z"
					/></svg
				>
				Starred
			</button>
		{/if}
		<label class={pill}>
			<span class="text-muted">Venue</span>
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
				<span class="text-muted">Min. fit</span>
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
				<span class="text-muted">Sort</span>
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
		<ul class="max-h-72 overflow-y-auto border-t border-hair py-1">
			{#each suggestions as s (s.venue)}
				<li>
					<button
						type="button"
						onclick={() => pickVenue(s.venue)}
						class="flex w-full items-baseline gap-2 px-3.5 py-1.5 text-left text-xs hover:bg-raised"
					>
						<span class="font-medium text-ink">{s.venue}</span>
						{#if s.example && s.example !== s.venue}<span class="min-w-0 text-muted"
								>{s.example}</span
							>{/if}
						<span class="ml-auto shrink-0 text-slate-400 tabular-nums">{s.papers}</span>
					</button>
				</li>
			{/each}
		</ul>
	{/if}
</form>
