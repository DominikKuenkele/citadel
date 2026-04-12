import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { Navigate, Route, Routes } from 'react-router-dom'
import { RequireAuth } from './components/RequireAuth'
import { AppShell } from './routes/AppShell'
import { BookmarksRoute } from './routes/BookmarksRoute'
import { ClustersRoute } from './routes/ClustersRoute'
import { FeedRoute } from './routes/FeedRoute'
import { SettingsRoute } from './routes/SettingsRoute'
import { StarredRoute } from './routes/StarredRoute'
import { StatusRoute } from './routes/StatusRoute'

const queryClient = new QueryClient({
    defaultOptions: {
        queries: {
            // Keep data fresh enough while avoiding a backend hit on every tab revisit.
            staleTime: 60_000,
            gcTime: 10 * 60_000,
            refetchOnWindowFocus: false,
            refetchOnReconnect: false,
        },
    },
})

export default function App() {
    return (
        <QueryClientProvider client={queryClient}>
            <RequireAuth>
                <Routes>
                    <Route element={<AppShell />}>
                        <Route path="/feed" element={<FeedRoute />} />
                        <Route path="/bookmarks" element={<BookmarksRoute />} />
                        <Route path="/starred" element={<StarredRoute />} />
                        <Route path="/status" element={<StatusRoute />} />
                        <Route path="/clusters" element={<ClustersRoute />} />
                        <Route path="/settings" element={<SettingsRoute />} />
                        <Route path="/" element={<Navigate to="/feed" replace />} />
                    </Route>
                </Routes>
            </RequireAuth>
        </QueryClientProvider>
    )
}
