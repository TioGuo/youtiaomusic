export const NARROW_WINDOW_BREAKPOINT = 920

export interface SidebarLayoutState {
  narrow: boolean
  collapsed: boolean
  wideCollapsed: boolean
}

export function createSidebarLayout(narrow: boolean): SidebarLayoutState {
  return {
    narrow,
    collapsed: narrow,
    wideCollapsed: false,
  }
}

export function syncSidebarViewport(state: SidebarLayoutState, narrow: boolean): SidebarLayoutState {
  if (state.narrow === narrow) return state
  return {
    narrow,
    collapsed: narrow ? true : state.wideCollapsed,
    wideCollapsed: state.wideCollapsed,
  }
}

export function toggleSidebarLayout(state: SidebarLayoutState): SidebarLayoutState {
  const nextCollapsed = !state.collapsed
  return {
    narrow: state.narrow,
    collapsed: nextCollapsed,
    wideCollapsed: state.narrow ? state.wideCollapsed : nextCollapsed,
  }
}

export function closeNarrowSidebar(state: SidebarLayoutState): SidebarLayoutState {
  if (!state.narrow || state.collapsed) return state
  return { ...state, collapsed: true }
}
