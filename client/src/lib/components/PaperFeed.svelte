<script lang="ts">
	import type { Snippet } from 'svelte';
	import type { PaperItem, PaperPage } from '#lib/api/generated/model/index.ts';

	let {
		first,
		loadPage,
		dimmed = false,
		paper,
		empty
	}: {
		first: PaperPage;
		loadPage: (page: number) => Promise<PaperPage>;
		// The list is about to be replaced. It stays readable meanwhile.
		dimmed?: boolean;
		paper: Snippet<[PaperItem]>;
		empty: Snippet;
	} = $props();

	let pages = $derived([first]);
	let loading = $state(false);
	// The list that a page could not be loaded for.
	let failedFor: PaperPage | undefined = $state();

	// Rankings can shift between two pages, which must not show a paper twice.
	const papers = $derived([
		...new Map(pages.flatMap((p) => p.papers).map((item) => [item.paperId, item])).values()
	]);
	const more = $derived(pages.length * first.pageSize < first.total);

	async function loadMore() {
		if (loading || !more) return;
		const list = first;
		loading = true;
		try {
			const next = await loadPage(pages.length + 1);
			// By now the filters may have changed, and with them the list.
			if (list === first) pages = [...pages, next];
		} catch (error) {
			console.warn('Loading a page failed', error);
			failedFor = list;
		} finally {
			loading = false;
		}
	}

	// Well before the end, so scrolling doesn't stop; again after each page, in case it is
	// still in view.
	function nearEnd(element: HTMLElement) {
		void pages.length;
		const observer = new IntersectionObserver(
			(entries) => {
				if (entries.some((entry) => entry.isIntersecting)) loadMore();
			},
			{ rootMargin: '800px' }
		);
		observer.observe(element);
		return () => observer.disconnect();
	}
</script>

<!-- Delayed, as anything quicker than that doesn't need a sign. -->
<div class={['transition-opacity delay-150 duration-150', dimmed && 'opacity-50']}>
	{#each papers as item (item.paperId)}
		{@render paper(item)}
	{:else}
		{@render empty()}
	{/each}
</div>
{#if more && failedFor === first}
	<p class="py-6 text-center text-sm text-slate-500 dark:text-slate-400">
		The next papers could not be loaded.
		<button
			type="button"
			class="text-blue-600 dark:text-blue-400 hover:underline"
			onclick={() => {
				failedFor = undefined;
				loadMore();
			}}>Try again</button
		>
	</p>
{:else if more}
	<p {@attach nearEnd} class="py-6 text-center text-sm text-slate-500 dark:text-slate-400">
		Loading…
	</p>
{/if}
