<script lang="ts">
	import type { GroupItem, PaperItem, TopicItem } from '#lib/api/generated/model/index.ts';
	import GroupPills from '#lib/components/GroupPills.svelte';
	import LibraryControls from '#lib/components/LibraryControls.svelte';
	import NoteField from '#lib/components/NoteField.svelte';
	import PaperCard from '#lib/components/PaperCard.svelte';
	import ScoreBar from '#lib/components/ScoreBar.svelte';
	import SeedControls from '#lib/components/SeedControls.svelte';

	let {
		paper,
		compact,
		inLibrary,
		topicId,
		topics,
		groups
	}: {
		paper: PaperItem;
		compact: boolean;
		// The library shows the whole abstract and the notes, the paper list the score.
		inLibrary: boolean;
		topicId: number | undefined;
		topics: TopicItem[];
		groups: GroupItem[];
	} = $props();

	// The paper's marks as changed here, until the list loads again.
	let entry = $derived(paper.entry);
	let seed = $derived(paper.seed);
</script>

<PaperCard {paper} detail={compact ? 'compact' : inLibrary ? 'full' : 'summary'}>
	{#snippet controls()}<LibraryControls paperId={paper.paperId} bind:entry />{/snippet}
	{#snippet below()}<GroupPills paperId={paper.paperId} {groups} bind:entry />{/snippet}
	{#if inLibrary}
		<NoteField paperId={paper.paperId} bind:entry />
	{:else}
		<ScoreBar score={paper.score} />
	{/if}
	<div class="mt-2.5 flex flex-wrap items-start gap-2">
		<SeedControls paperId={paper.paperId} {topicId} {topics} bind:seed />
	</div>
</PaperCard>
