import type {
	DatePrecision,
	Factor,
	Score,
	ScoreComponent,
	Tier
} from '#lib/api/generated/model/index.ts';

export function authorsLabel(authors: readonly string[]): string {
	return authors.length > 4 ? `${authors.slice(0, 4).join(', ')} et al.` : authors.join(', ');
}

const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

export function publishedLabel(day: string, precision: DatePrecision): string {
	const [year = '', month = '', date = ''] = day.split('-');
	switch (precision) {
		case 'day':
			return `${date}.${month}.${year}`;
		case 'month':
			return `${months[Number(month) - 1] ?? month} ${year}`;
		case 'year':
			return year;
	}
}

// In the viewer's time zone.
export function dateTimeLabel(iso: string): string {
	const t = new Date(iso);
	const two = (n: number) => String(n).padStart(2, '0');
	return `${two(t.getDate())}.${two(t.getMonth() + 1)}.${t.getFullYear()} ${two(t.getHours())}:${two(t.getMinutes())}`;
}

export function countLabel(n: number): string {
	return n.toLocaleString('en');
}

export function percent(x: number): string {
	return `${Math.round(x * 100)}%`;
}

export const tierLabel: Record<Tier, string> = {
	tier1: 'Tier 1',
	tier2: 'Tier 2',
	workshop: 'Workshop',
	preprint: 'Preprint'
};

export const tierColour: Record<Tier, string> = {
	tier1: 'bg-emerald-600',
	tier2: 'bg-blue-600',
	workshop: 'bg-amber-600',
	preprint: 'bg-slate-500'
};

export const factorLabel: Record<Factor, string> = {
	topicFit: 'Topic fit',
	recency: 'Recency',
	citations: 'Citations',
	authorReputation: 'Author rep.',
	venueTier: 'Venue'
};

export const factorColour: Record<Factor, string> = {
	topicFit: '#8b5cf6',
	recency: '#0ea5e9',
	citations: '#f59e0b',
	authorReputation: '#ec4899',
	venueTier: '#10b981'
};

const tiers: Tier[] = ['tier1', 'tier2', 'workshop', 'preprint'];

export function rawLabel(c: ScoreComponent, score: Score): string {
	switch (c.factor) {
		case 'topicFit':
			return `cosine ${c.raw.toFixed(3)}`;
		case 'recency':
			return `${c.raw.toFixed(0)} days old`;
		case 'citations':
			return `${c.raw.toFixed(0)} citations`;
		case 'authorReputation': {
			const known = (h: number | undefined) => (h === undefined ? '?' : String(h));
			const positions =
				score.lastAuthorHIndex !== undefined
					? ` · first ${known(score.firstAuthorHIndex)} · last ${known(score.lastAuthorHIndex)}`
					: score.firstAuthorHIndex !== undefined
						? ` · ${score.firstAuthorHIndex}`
						: '';
			return `h-index ${c.raw.toFixed(1)}${positions}`;
		}
		case 'venueTier': {
			const tier = tiers[Math.round(c.raw)];
			return tier ? tierLabel[tier] : '';
		}
	}
}
