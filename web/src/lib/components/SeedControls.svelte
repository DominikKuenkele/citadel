<script lang="ts">
	import {
		deleteApiTopicsTopicIdPapersPaperIdSeed,
		putApiTopicsTopicIdPapersPaperIdSeed
	} from '#lib/api/generated/client.ts';
	import type { Polarity, TopicItem } from '#lib/api/generated/model/index.ts';

	import { ok } from '#lib/api/ok.ts';

	let {
		paperId,
		topicId,
		topics,
		seed = $bindable()
	}: {
		paperId: number;
		topicId: number | undefined;
		topics: TopicItem[];
		seed: Polarity | undefined;
	} = $props();

	let seededAs: string | undefined = $state();

	async function toggle(polarity: Polarity) {
		if (topicId === undefined) return;
		const before = seed;
		seed = before === polarity ? undefined : polarity;
		try {
			if (before === polarity) {
				seed = ok(await deleteApiTopicsTopicIdPapersPaperIdSeed(topicId, paperId)).seed;
				return;
			}
			const r = ok(await putApiTopicsTopicIdPapersPaperIdSeed(topicId, paperId, { polarity }));
			if (r.outcome === 'changed') {
				seed = r.seed;
			} else {
				seed = before;
				alert(r.reason);
			}
		} catch (error) {
			seed = before;
			throw error;
		}
	}

	// Without a topic open, a paper can still be made a positive seed of any topic.
	async function seedOf(topic: TopicItem) {
		const r = ok(
			await putApiTopicsTopicIdPapersPaperIdSeed(topic.topicId, paperId, { polarity: 'positive' })
		);
		if (r.outcome === 'changed') seededAs = topic.name;
		else alert(r.reason);
	}

	const on =
		'border-blue-200 bg-blue-50 text-blue-600 dark:border-blue-800 dark:bg-blue-950 dark:text-blue-300';
	const off =
		'border-slate-300 bg-white text-slate-500 hover:bg-slate-50 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-400 dark:hover:bg-slate-800';
</script>

{#if topicId !== undefined}
	<span class="inline-flex flex-wrap gap-2">
		{#each [['positive', 'More like this'], ['negative', 'Less like this']] as const as [polarity, label] (polarity)}
			<button
				type="button"
				onclick={() => toggle(polarity)}
				aria-pressed={seed === polarity}
				class={[
					'rounded border px-2.5 py-1 text-xs max-md:px-3.5 max-md:py-2.5 max-md:text-sm',
					seed === polarity ? on : off
				]}>{seed === polarity ? `✓ ${label}` : label}</button
			>
		{/each}
	</span>
{:else if seededAs}
	<span class="inline-block rounded border px-2.5 py-1 text-xs {on}">✓ Seed of {seededAs}</span>
{:else if topics.length > 0}
	<select
		aria-label="Make this a seed of a topic"
		onchange={(e) => {
			const topic = topics.find((t) => String(t.topicId) === e.currentTarget.value);
			if (topic) seedOf(topic);
		}}
		class="rounded border border-slate-300 bg-white px-2 py-1 text-xs text-slate-500 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-400"
	>
		<option value="" selected disabled>Seed of topic…</option>
		{#each topics as topic (topic.topicId)}<option value={topic.topicId}>{topic.name}</option
			>{/each}
	</select>
{/if}
