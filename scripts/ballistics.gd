class_name Ballistics
extends RefCounted

# ============================================================
# PHYSICAL CONSTANTS
# ============================================================
const G          := 9.80665         # m/s² standard gravity
const EARTH_OMEGA := 7.2921e-5      # rad/s Earth rotation
const BC_G7_TO_SI := 703.07         # G7 BC lb/in² → kg/m²
const GR_TO_KG   := 0.00006480      # grains → kg
const MPS_TO_FPS := 3.28084
const J_TO_FTLB  := 0.737562

# ============================================================
# CARTRIDGE PRESETS
# ============================================================
const CARTRIDGES := {
	"308_Win": {
		"name": ".308 Win 175gr SMK",
		"mv_mps": 800.0,
		"mass_gr": 175.0,
		"bc_g7": 0.243,
		"diameter_in": 0.308,
		"twist_in": 11.25,
		"rh_twist": true,
		"mv_sd_mps": 3.0,   # muzzle velocity std-dev (ES simulation)
	},
	"338_Lapua": {
		"name": ".338 Lapua 250gr Scenar",
		"mv_mps": 920.0,
		"mass_gr": 250.0,
		"bc_g7": 0.371,
		"diameter_in": 0.338,
		"twist_in": 10.0,
		"rh_twist": true,
		"mv_sd_mps": 4.0,
	},
	"50_BMG": {
		"name": ".50 BMG 750gr A-Max",
		"mv_mps": 930.0,
		"mass_gr": 750.0,
		"bc_g7": 0.679,
		"diameter_in": 0.500,
		"twist_in": 15.0,
		"rh_twist": true,
		"mv_sd_mps": 5.0,
	},
}

# ============================================================
# G7 DRAG TABLE  (Mach → Cd)
# Source: JBM Ballistics G7 standard projectile
# ============================================================
const G7_TABLE: Array = [
	[0.000, 0.1198], [0.050, 0.1197], [0.100, 0.1196],
	[0.150, 0.1194], [0.200, 0.1193], [0.250, 0.1194],
	[0.300, 0.1194], [0.350, 0.1194], [0.400, 0.1193],
	[0.450, 0.1193], [0.500, 0.1194], [0.550, 0.1193],
	[0.600, 0.1194], [0.650, 0.1197], [0.700, 0.1202],
	[0.725, 0.1207], [0.750, 0.1215], [0.775, 0.1226],
	[0.800, 0.1242], [0.825, 0.1266], [0.850, 0.1306],
	[0.875, 0.1368], [0.900, 0.1464], [0.925, 0.1660],
	[0.950, 0.2054], [0.975, 0.2993], [1.000, 0.3803],
	[1.025, 0.4015], [1.050, 0.4043], [1.075, 0.4034],
	[1.100, 0.4014], [1.150, 0.3955], [1.200, 0.3884],
	[1.300, 0.3749], [1.400, 0.3605], [1.500, 0.3459],
	[1.600, 0.3316], [1.700, 0.3169], [1.800, 0.3021],
	[1.900, 0.2877], [2.000, 0.2732], [2.500, 0.2208],
	[3.000, 0.1935], [3.500, 0.1797], [4.000, 0.1739],
	[4.500, 0.1793], [5.000, 0.1876],
]

static func g7_cd(mach: float) -> float:
	mach = clampf(mach, 0.0, 5.0)
	for i in range(G7_TABLE.size() - 1):
		if mach <= G7_TABLE[i + 1][0]:
			var t: float = (mach - float(G7_TABLE[i][0])) / (float(G7_TABLE[i + 1][0]) - float(G7_TABLE[i][0]))
			return lerpf(float(G7_TABLE[i][1]), float(G7_TABLE[i + 1][1]), t)
	return float(G7_TABLE[-1][1])

# ============================================================
# ATMOSPHERE
# ============================================================
static func air_density(altitude_m: float, temp_c: float, humidity: float = 0.5) -> float:
	var T  := temp_c + 273.15
	var P  := 101325.0 * pow(1.0 - 2.2558e-5 * altitude_m, 5.2559)
	# Buck eq. saturation vapor pressure
	var Psat := 611.21 * exp((18.678 - temp_c / 234.5) * (temp_c / (257.14 + temp_c)))
	var Pv   := humidity * Psat
	return (P - 0.378 * Pv) / (287.058 * T)

static func speed_of_sound(temp_c: float) -> float:
	return 331.3 * sqrt(1.0 + temp_c / 273.15)

# ============================================================
# DRAG ACCELERATION
# vel_rel: bullet velocity minus wind (3D, m/s)
# ============================================================
static func drag_accel(vel_rel: Vector3, bc_g7: float, rho: float, temp_c: float = 15.0) -> Vector3:
	var speed := vel_rel.length()
	if speed < 0.5:
		return Vector3.ZERO
	var mach  := speed / speed_of_sound(temp_c)
	var cd    := g7_cd(mach)
	var bc_si := bc_g7 * BC_G7_TO_SI          # kg/m²
	# F_drag/m = rho * v² * Cd / (2 * BC_SI)
	var decel := (rho * speed * speed * cd) / (2.0 * bc_si)
	return -vel_rel.normalized() * decel

# ============================================================
# CORIOLIS ACCELERATION
# Godot frame: X = East, Y = Up, Z = -North
# ============================================================
static func coriolis_accel(vel: Vector3, latitude_deg: float) -> Vector3:
	var lat := deg_to_rad(latitude_deg)
	var omega := Vector3(
		0.0,
		EARTH_OMEGA * sin(lat),    # vertical (Up)
		-EARTH_OMEGA * cos(lat)    # northward (-Z)
	)
	return -2.0 * omega.cross(vel)

# ============================================================
# SPIN DRIFT ACCELERATION
# Litz formula: drift_in = 1.25 * (SG + 1.2) * tof^1.83
# ============================================================
static func spin_drift_accel(vel: Vector3, tof: float,
		sg: float = 1.5, rh_twist: bool = true) -> Vector3:
	if tof < 0.01:
		return Vector3.ZERO
	# Second derivative of Litz drift formula
	var a_mag := 0.0254 * 1.25 * (sg + 1.2) * 1.83 * 0.83 * pow(tof, -0.17)
	var fwd   := -vel.normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	if right.length_squared() < 0.001:
		right = Vector3.RIGHT
	return right * (1.0 if rh_twist else -1.0) * a_mag

# ============================================================
# AERODYNAMIC JUMP  (one-time velocity correction at firing)
# Returns delta-v to add to muzzle velocity
# ============================================================
static func aero_jump_dv(wind: Vector3, muzzle_dir: Vector3,
		bc_g7: float, mv_mps: float) -> Vector3:
	var h_wind   := Vector3(wind.x, 0.0, wind.z)
	var h_muzzle := Vector3(muzzle_dir.x, 0.0, muzzle_dir.z).normalized()
	var crosswind := h_wind - h_wind.project(h_muzzle)
	var cw_speed  := crosswind.length()
	if cw_speed < 0.01:
		return Vector3.ZERO
	var mv_fps    := mv_mps * MPS_TO_FPS
	# AJ in mrad ≈ cw_mps * 17.6 / (BC_G7 * mv_fps)
	var aj_mrad   := cw_speed * 17.6 / (bc_g7 * mv_fps)
	# Convert mrad to velocity (vertical)
	var jump_dir  := h_muzzle.cross(crosswind.normalized()).normalized()
	return jump_dir * tan(aj_mrad * 0.001) * mv_mps

# ============================================================
# TRANSONIC PERTURBATION
# Random angular error as bullet decelerates through Mach 0.9-1.2
# ============================================================
static func transonic_perturb(vel: Vector3, bc_g7: float, temp_c: float = 15.0) -> Vector3:
	var mach := vel.length() / speed_of_sound(temp_c)
	if mach < 0.88 or mach > 1.25:
		return Vector3.ZERO
	var sigma := 0.0008 / bc_g7   # radians — lower BC = less stable
	var r1 := randfn(0.0, sigma)
	var r2 := randfn(0.0, sigma * 0.5)
	var ax  := vel.cross(Vector3.UP).normalized()
	if ax.length_squared() < 0.001:
		ax = Vector3.RIGHT
	return vel.rotated(Vector3.UP, r1).rotated(ax, r2) - vel

# ============================================================
# EQUATIONS OF MOTION  →  [dpos/dt, dvel/dt]
# ============================================================
static func eom(_pos: Vector3, vel: Vector3, tof: float,
		bc_g7: float, wind: Vector3, rho: float, temp_c: float,
		latitude_deg: float, sg: float, rh_twist: bool) -> Array:
	var a := Vector3.ZERO
	a += drag_accel(vel - wind, bc_g7, rho, temp_c)
	a += Vector3(0.0, -G, 0.0)
	a += coriolis_accel(vel, latitude_deg)
	a += spin_drift_accel(vel, tof, sg, rh_twist)
	return [vel, a]

# ============================================================
# RK4 INTEGRATION  →  [new_pos, new_vel]
# ============================================================
static func rk4(pos: Vector3, vel: Vector3, tof: float, dt: float,
		bc_g7: float, wind: Vector3, rho: float, temp_c: float,
		latitude_deg: float, sg: float, rh_twist: bool) -> Array:
	var k1 := eom(pos,               vel,               tof,         bc_g7, wind, rho, temp_c, latitude_deg, sg, rh_twist)
	var k2 := eom(pos+k1[0]*dt*0.5, vel+k1[1]*dt*0.5, tof+dt*0.5, bc_g7, wind, rho, temp_c, latitude_deg, sg, rh_twist)
	var k3 := eom(pos+k2[0]*dt*0.5, vel+k2[1]*dt*0.5, tof+dt*0.5, bc_g7, wind, rho, temp_c, latitude_deg, sg, rh_twist)
	var k4 := eom(pos+k3[0]*dt,     vel+k3[1]*dt,     tof+dt,     bc_g7, wind, rho, temp_c, latitude_deg, sg, rh_twist)
	return [
		pos + (k1[0] + 2.0*k2[0] + 2.0*k3[0] + k4[0]) * (dt/6.0),
		vel + (k1[1] + 2.0*k2[1] + 2.0*k3[1] + k4[1]) * (dt/6.0),
	]

# ============================================================
# UTILITY
# ============================================================
static func ke_joules(vel_mps: float, mass_gr: float) -> float:
	return 0.5 * (mass_gr * GR_TO_KG) * vel_mps * vel_mps

static func ke_ftlb(vel_mps: float, mass_gr: float) -> float:
	return ke_joules(vel_mps, mass_gr) * J_TO_FTLB

static func meters_to_mil(delta_m: float, range_m: float) -> float:
	if range_m < 0.1: return 0.0
	return (delta_m / range_m) * 1000.0

static func mil_to_moa(mil: float) -> float:
	return mil * 3.43775

static func mass_kg(mass_gr: float) -> float:
	return mass_gr * GR_TO_KG
