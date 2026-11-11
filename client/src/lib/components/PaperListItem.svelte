<script lang="ts">
	import type { GroupItem, PaperItem, TopicItem } from '#lib/api/generated/model/index.ts';
	import GroupPills from '#lib/components/GroupPills.svelte';
	import LibraryControls from '#lib/components/LibraryControls.svelte';
	import PaperCard from '#lib/components/PaperCard.svelte';
	import SeedControls from '#lib/components/SeedControls.svelte';

	let {
		paper,
		compact,
		grabbable = false,
		seeding,
		groups,
		ongroupschange
	}: {
		paper: PaperItem;
		compact: boolean;
		grabbable?: boolean;
		seeding?: { topicId: number | undefined; topics: TopicItem[] };
		groups: GroupItem[];
		ongroupschange?: () => void;
	} = $props();

	let entry = $derived(paper.entry);
	let seed = $derived(paper.seed);
</script>

<PaperCard {paper} {grabbable} preview={!compact}>
	{#snippet controls()}
		<LibraryControls paperId={paper.paperId} sourcePdf={paper.sourcePdf} bind:entry />
	{/snippet}
	{#snippet below()}<GroupPills
			paperId={paper.paperId}
			{groups}
			onchange={ongroupschange}
			bind:entry
		/>{/snippet}
	{#if seeding}
		<div class="mt-2.5 flex flex-wrap items-start gap-2">
			<SeedControls paperId={paper.paperId} {...seeding} bind:seed />
		</div>
	{/if}
</PaperCard>
