import { resolve } from '$app/paths';

export const primaryTabs = [
	{ href: resolve('/'), label: 'Papers', icon: 'M4 3h9l3 3v11H4zM7 8h6M7 11h6M7 14h4' },
	{
		href: resolve('/library'),
		label: 'Library',
		icon: 'M3 4h3v13H3zM8 4h3v13H8zM13.2 4.5l2.9-.7 2.9 12.6-2.9.7z'
	}
];

export const secondaryTabs = [
	{
		href: resolve('/topics'),
		label: 'Topics',
		icon: 'M10 2v3M10 15v3M2 10h3M15 10h3M10 7a3 3 0 1 0 0 6 3 3 0 0 0 0-6z'
	},
	{
		href: resolve('/settings'),
		label: 'Settings',
		icon: 'M3 6h8M15 6h2M3 14h2M9 14h8M13 4v4M7 12v4'
	},
	{ href: resolve('/status'), label: 'Status', icon: 'M3 11h3l2-6 4 11 2-5h3' }
];

export const tabs = [...primaryTabs, ...secondaryTabs];

export function isActive(href: string, pathname: string): boolean {
	return href === resolve('/') ? pathname === href : pathname.startsWith(href);
}
