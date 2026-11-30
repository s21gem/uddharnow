from api.routes import analytics, auth, incidents, meta, places, reports, roads, routing, tiles, units

ROUTERS = [meta.router, auth.router, reports.router, incidents.router, units.router,
           roads.router, routing.router, places.router, analytics.router]

# Served outside /api/v1 so the map can use a plain /tiles/{z}/{x}/{y}.png address.
ROOT_ROUTERS = [tiles.router]
