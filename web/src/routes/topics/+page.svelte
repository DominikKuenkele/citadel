<script lang="ts">
	import {
		deleteApiTopicsTopicIdPapersPaperIdSeed,
		getApiTopics,
		postApiTopics,
		postApiTopicsTopicIdSeeds
	} from '#lib/api/generated/client.ts';
	import type { TopicsState } from '#lib/api/generated/model/index.ts';
	import { ok } from '#lib/api/ok.ts';
	import Notice from '#lib/components/Notice.svelte';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import Section from '#lib/components/Section.svelte';
	import { buttonClass, inputClass, primaryButtonClass } from '#lib/ui.ts';
	import type { PageProps } from './$types';

	let { data }: PageProps = $props();

	let topics = $derived(data.topics);
	let notice: string | undefined = $state();

	function show(state: TopicsState, form: HTMLFormElement) {
		topics = state.topics;
		notice = state.notice;
		if (!state.notice) form.reset();
	}

	function field(event: SubmitEvent, name: string): [HTMLFormElement, string] {
		event.preventDefault();
		const form = event.currentTarget as HTMLFormElement;
		return [form, String(new FormData(form).get(name))];
	}

	async function addTopic(event: SubmitEvent) {
		const [form, name] = field(event, 'name');
		show(ok(await postApiTopics({ name })), form);
	}

	async function addSeed(event: SubmitEvent, topicId: number) {
		const [form, paper] = field(event, 'paper');
		show(ok(await postApiTopicsTopicIdSeeds(topicId, { paper })), form);
	}

	async function removeSeed(topicId: number, paperId: number) {
		ok(await deleteApiTopicsTopicIdPapersPaperIdSeed(topicId, paperId));
		topics = (await getApiTopics()).data;
	}
</script>

<PageHeader
	title="Topics"
	description="Each topic is defined by seed papers: papers similar to its positive seeds rank higher, papers closer to a negative seed lower."
/>

<div class="mt-4 space-y-4">
	<Notice message={notice} />
	<Section>
		<form onsubmit={addTopic} class="flex flex-col gap-2 sm:flex-row">
			<input
				name="name"
				required
				aria-label="New topic"
				placeholder="New topic, e.g. LLM evaluation"
				class="{inputClass} flex-1"
			/>
			<button type="submit" class={primaryButtonClass}>Add topic</button>
		</form>
	</Section>
	{#each topics as topic (topic.topicId)}
		<Section>
			<h2 class="mb-3 text-lg font-semibold">{topic.name}</h2>
			<form
				onsubmit={(e) => addSeed(e, topic.topicId)}
				class="mb-3 flex flex-col gap-2 sm:flex-row"
			>
				<input
					name="paper"
					required
					aria-label="Seed paper for {topic.name}"
					placeholder="arXiv or ACL Anthology id or link, e.g. 2605.19220 or 2024.acl-long.1"
					class="{inputClass} flex-1"
				/>
				<button type="submit" class={buttonClass}>Add seed paper</button>
			</form>
			<ul class="divide-y divide-slate-100 dark:divide-slate-800">
				{#each topic.seeds as seed (seed.paperId)}
					<li class="flex flex-wrap items-center gap-2 py-2 text-sm">
						<span
							class={[
								'rounded px-2 py-0.5 text-xs font-semibold text-white',
								seed.polarity === 'positive' ? 'bg-emerald-600' : 'bg-rose-600'
							]}>{seed.polarity}</span
						>
						<a
							href={seed.link}
							target="_blank"
							rel="noopener noreferrer"
							class="min-w-0 flex-1 text-blue-600 hover:underline dark:text-blue-400"
							>{seed.title}</a
						>
						<span class="text-xs text-slate-500 dark:text-slate-400">
							{seed.hasEmbedding ? 'embedded' : 'no embedding yet'}
						</span>
						<button
							type="button"
							onclick={() => removeSeed(topic.topicId, seed.paperId)}
							class="rounded border border-slate-300 px-2.5 py-1 text-xs text-slate-500 hover:bg-slate-50 dark:border-slate-700 dark:text-slate-400 dark:hover:bg-slate-800"
							>Remove</button
						>
					</li>
				{:else}
					<li class="text-sm text-slate-500 dark:text-slate-400">No seed papers yet.</li>
				{/each}
			</ul>
		</Section>
	{/each}
</div>
