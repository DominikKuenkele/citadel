<script lang="ts">
	import type { GroupItem, PaperItem, TopicItem } from '#lib/api/generated/model/index.ts';
	import GroupPills from '#lib/components/GroupPills.svelte';
	import LibraryControls from '#lib/components/LibraryControls.svelte';
	import PaperCard from '#lib/components/PaperCard.svelte';
	import ScoreBar from '#lib/components/ScoreBar.svelte';
	import SeedControls from '#lib/components/SeedControls.svelte';

	let {
		paper,
		compact,
		grabbable = false,
		topicId,
		topics,
		groups
	}: {
		paper: PaperItem;
		compact: boolean;
		grabbable?: boolean;
		topicId: number | undefined;
		topics: TopicItem[];
		groups: GroupItem[];
	} = $props();

	// The paper's marks as changed here, until the list loads again.
	let entry = $derived(paper.entry);
	let seed = $derived(paper.seed);
</script>

<PaperCard {paper} {grabbable} startOpen={!compact}>
	{#snippet controls()}<LibraryControls paperId={paper.paperId} bind:entry />{/snippet}
	{#snippet below()}<GroupPills paperId={paper.paperId} {groups} bind:entry />{/snippet}
	<ScoreBar score={paper.score} />
	<div class="mt-2.5 flex flex-wrap items-start gap-2">
		<SeedControls paperId={paper.paperId} {topicId} {topics} bind:seed />
	</div>
</PaperCard>
