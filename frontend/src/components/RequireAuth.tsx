import { ReactNode, useEffect } from 'react';
import { useAuth } from 'react-oidc-context';

const authDisabled = import.meta.env.VITE_AUTH_DISABLED === 'true'

export function RequireAuth({ children }: { children: ReactNode }) {
    const auth = useAuth();

    if (authDisabled) {
        return <>{children}</>
    }

    useEffect(() => {
        if (!auth.isLoading && !auth.isAuthenticated && !auth.activeNavigator && !auth.error) {
            auth.signinRedirect();
        }
    }, [auth.isLoading, auth.isAuthenticated, auth.activeNavigator, auth.error]);

    if (auth.isLoading || auth.activeNavigator) {
        const label = auth.activeNavigator === 'signoutRedirect' ? 'Signing out…' : 'Signing in…'
        return (
            <div className="flex h-screen w-screen items-center justify-center bg-gray-950">
                <div className="flex flex-col items-center gap-3 text-gray-400">
                    <div className="h-8 w-8 animate-spin rounded-full border-2 border-gray-600 border-t-blue-500" />
                    <span className="text-sm">{label}</span>
                </div>
            </div>
        );
    }

    if (auth.error) {
        return (
            <div className="flex h-screen w-screen items-center justify-center bg-gray-950">
                <div className="flex flex-col items-center gap-3">
                    <div className="text-sm text-red-400">Authentication failed.</div>
                    <button
                        className="rounded bg-blue-600 px-3 py-1.5 text-sm text-white hover:bg-blue-500"
                        onClick={() => auth.signinRedirect()}
                    >
                        Try again
                    </button>
                </div>
            </div>
        );
    }

    if (!auth.isAuthenticated) {
        return null;
    }

    return <>{children}</>;
}
