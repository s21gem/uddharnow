from api.routes import analytics, auth, incidents, meta, reports, roads, routing, units

ROUTERS = [meta.router, auth.router, reports.router, incidents.router, units.router,
           roads.router, routing.router, analytics.router]
