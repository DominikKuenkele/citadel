<script lang="ts">
	import {
		deleteApiGroupsGroupId,
		postApiGroups,
		putApiGroupsGroupIdName,
		putApiGroupsGroupIdPlace,
		putApiPapersPaperIdGroupsGroupId
	} from '#lib/api/generated/client.ts';
	import type { GroupItem, GroupsOutcome } from '#lib/api/generated/model/index.ts';
	import { ok } from '#lib/api/ok.ts';
	import { groupDrag, paperDrag } from '#lib/drag.ts';

	let {
		groups,
		active,
		href,
		hideHref,
		onchange
	}: {
		groups: GroupItem[];
		active: number | undefined;
		href: (group?: number) => string;
		hideHref: string;
		// After a change the list may show other papers, e.g. once a group is deleted.
		onchange: (groups: GroupItem[]) => void;
	} = $props();

	type Place = 'before' | 'inside' | 'after';
	let editing: { kind: 'add'; parent: number | null } | { kind: 'rename'; group: number } | null =
		$state(null);
	let target: { group: number; place: Place } | null = $state(null);
	let flashed: { group: number; ok: boolean } | null = $state(null);

	function applied(outcome: GroupsOutcome) {
		if (outcome.outcome === 'refused') alert(outcome.reason);
		else onchange(outcome.groups);
	}

	async function save(name: string) {
		const what = editing;
		editing = null;
		if (!what || !name.trim()) return;
		applied(
			what.kind === 'add'
				? ok(await postApiGroups({ name, parent: what.parent ?? undefined }))
				: ok(await putApiGroupsGroupIdName(what.group, { name }))
		);
	}

	async function remove(group: GroupItem) {
		if (
			confirm(
				`Delete ${group.name} and the groups below it? Its papers stay in your library if anything else keeps them there.`
			)
		)
			applied(ok(await deleteApiGroupsGroupId(group.groupId)));
	}

	// The upper or lower third of a row places the dragged group before or after it, the middle
	// puts it inside.
	function placeAt(event: DragEvent, row: HTMLElement): Place {
		const { top, height } = row.getBoundingClientRect();
		const y = (event.clientY - top) / height;
		return y < 1 / 3 ? 'before' : y > 2 / 3 ? 'after' : 'inside';
	}

	async function drop(event: DragEvent, onto: GroupItem) {
		event.preventDefault();
		const place = target?.place ?? 'inside';
		target = null;
		const paper = event.dataTransfer?.getData(paperDrag);
		if (paper) {
			const r = ok(await putApiPapersPaperIdGroupsGroupId(Number(paper), onto.groupId));
			flashed = { group: onto.groupId, ok: r.outcome !== 'refused' };
			setTimeout(() => (flashed = null), 900);
			if (r.outcome === 'refused') alert(r.reason);
			else onchange(groups);
			return;
		}
		const dragged = Number(event.dataTransfer?.getData(groupDrag));
		if (!dragged || dragged === onto.groupId) return;
		const parent = place === 'inside' ? onto.groupId : (onto.parentId ?? null);
		const siblings = groups.filter((g) => (g.parentId ?? null) === parent && g.groupId !== dragged);
		const index = siblings.findIndex((g) => g.groupId === onto.groupId);
		const position = place === 'inside' ? siblings.length : place === 'before' ? index : index + 1;
		applied(ok(await putApiGroupsGroupIdPlace(dragged, { parent: parent ?? undefined, position })));
	}

	function over(event: DragEvent, group: GroupItem) {
		const types = event.dataTransfer?.types ?? [];
		if (!types.includes(paperDrag) && !types.includes(groupDrag)) return;
		event.preventDefault();
		const row = event.currentTarget as HTMLElement;
		target = {
			group: group.groupId,
			place: types.includes(paperDrag) ? 'inside' : placeAt(event, row)
		};
	}

	const row = 'truncate rounded px-2 py-1 transition-colors';
	const iconButton =
		'h-6 w-6 shrink-0 rounded text-slate-400 opacity-0 group-hover/row:opacity-100 hover:bg-slate-200 hover:text-slate-700 focus:opacity-100 [@media(hover:none)]:opacity-100 dark:hover:bg-slate-700 dark:hover:text-slate-200';
	const input =
		'w-full rounded-md border border-slate-300 bg-white px-2 py-1 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-slate-100';
</script>

{#snippet nameInput(value: string)}
	<!-- svelte-ignore a11y_autofocus -->
	<input
		{value}
		autofocus
		class={input}
		onkeydown={(e) => {
			if (e.key === 'Enter') save(e.currentTarget.value);
			else if (e.key === 'Escape') editing = null;
		}}
		onblur={() => (editing = null)}
	/>
{/snippet}

<div
	class="rounded-xl border border-slate-200 bg-white p-4 text-sm shadow-sm dark:border-slate-800 dark:bg-slate-900"
>
	<div class="mb-1 flex items-center justify-between">
		<h2 class="text-xs font-semibold tracking-wide text-slate-500 uppercase dark:text-slate-400">
			Groups
		</h2>
		<a
			href={hideHref}
			title="Hide groups"
			aria-label="Hide groups"
			class="flex h-6 w-6 items-center justify-center rounded text-slate-400 hover:bg-slate-100 hover:text-slate-700 dark:hover:bg-slate-800 dark:hover:text-slate-200"
			>«</a
		>
	</div>
	<a
		href={href()}
		class={[
			row,
			'block',
			active === undefined
				? 'font-medium text-blue-600 dark:text-blue-400'
				: 'text-slate-700 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-800'
		]}>All papers</a
	>
	<ul>
		{#each groups as g (g.groupId)}
			<li style:padding-left="{g.depth * 0.75}rem">
				{#if editing?.kind === 'rename' && editing.group === g.groupId}
					{@render nameInput(g.name)}
				{:else}
					<div
						role="treeitem"
						tabindex="-1"
						aria-selected={active === g.groupId}
						draggable="true"
						ondragstart={(e) => e.dataTransfer?.setData(groupDrag, String(g.groupId))}
						ondragover={(e) => over(e, g)}
						ondragleave={() => (target = null)}
						ondrop={(e) => drop(e, g)}
						class={[
							'group/row flex items-center rounded',
							target?.group === g.groupId &&
								target.place === 'inside' &&
								'bg-blue-100 ring-2 ring-blue-400 dark:bg-blue-950',
							target?.group === g.groupId &&
								target.place === 'before' &&
								'shadow-[inset_0_2px_0_0] shadow-blue-500',
							target?.group === g.groupId &&
								target.place === 'after' &&
								'shadow-[inset_0_-2px_0_0] shadow-blue-500',
							flashed?.group === g.groupId &&
								(flashed.ok ? 'bg-emerald-100 dark:bg-emerald-950' : 'bg-red-100 dark:bg-red-950')
						]}
					>
						<a
							href={href(g.groupId)}
							draggable="false"
							class={[
								row,
								'min-w-0 flex-1 cursor-grab',
								active === g.groupId
									? 'font-medium text-blue-600 dark:text-blue-400'
									: 'text-slate-700 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-800'
							]}>{g.name}</a
						>
						<button
							type="button"
							class={iconButton}
							title="Rename {g.name}"
							aria-label="Rename {g.name}"
							onclick={() => (editing = { kind: 'rename', group: g.groupId })}>✎</button
						>
						<button
							type="button"
							class={iconButton}
							title="Add a group to {g.name}"
							aria-label="Add a group to {g.name}"
							onclick={() => (editing = { kind: 'add', parent: g.groupId })}>+</button
						>
						<button
							type="button"
							class={iconButton}
							title="Delete {g.name}"
							aria-label="Delete {g.name}"
							onclick={() => remove(g)}>×</button
						>
					</div>
				{/if}
				{#if editing?.kind === 'add' && editing.parent === g.groupId}
					<div style:padding-left="0.75rem">{@render nameInput('')}</div>
				{/if}
			</li>
		{/each}
	</ul>
	{#if editing?.kind === 'add' && editing.parent === null}
		{@render nameInput('')}
	{/if}
	<button
		type="button"
		onclick={() => (editing = { kind: 'add', parent: null })}
		class="mt-1 w-full rounded px-2 py-1 text-left text-xs font-medium text-blue-600 hover:bg-slate-100 dark:text-blue-400 dark:hover:bg-slate-800"
		>+ New group</button
	>
	<p class="mt-2 text-xs text-slate-500 dark:text-slate-400">
		Drag groups to order or nest them, and papers onto a group to add them.
	</p>
</div>
