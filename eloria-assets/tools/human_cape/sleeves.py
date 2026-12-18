"""Shape both cape tabs around the moving upper arms.

The game knows the two elbow directions but has no per-vertex collision pass
on a standing player. Fit a small set of shapes to the exact blends the player
will use. Account for the original drape while raising and lowering a bow.
"""

import numpy as np
from scipy.ndimage import maximum_filter
from scipy.ndimage import gaussian_filter as smooth

from capture import Contact, fade, posture_indices, pressure, rig
from tailor import (
    bow_sweeps,
    face_normals,
    fitting_poses,
    lined_shell,
    normal_direction,
    relieve_folds,
    unit,
    yoke_faces,
)


def arm_weights(sex, poses, bow):
    """Keep in sync with Shoulders in human_cape_fit.gd. Work in spine space."""
    names, _ = rig(sex)
    upper = [names.index("upperarm_" + side) for side in ("r", "l")]
    lower = [names.index("lowerarm_" + side) for side in ("r", "l")]
    arms = unit((poses[:, lower] - poses[:, upper])[:, :, :, 3])
    # Inward is positive on both sides.
    arms[:, 1, 0] *= -1
    if bow:
        right = arms[:, 0]
        # The elbow rises across the chest and opens out at full draw.
        high = fade(-0.53, 0.305, right @ [0.40, 0.8, 0.43])
        high *= 1.0 - 0.455 * fade(0.14, -0.31, right[:, 0]) * fade(
            -0.3, 0.02, right[:, 1]
        )
        return np.column_stack([high, 1.0 - high])

    # At the start of a shot both elbows can sweep forward together.
    # Give that short crossing its own shape so it doesn't hold the
    # opposite tab up when one arm has already dropped.
    raised = fade(-0.435, np.array([0.535, 0.34]), arms @ [0.50, 1.0, 0.35])
    raised /= np.maximum(1.0, raised.sum(1, keepdims=True))
    both = fade(1.057, 1.40, (arms[:, :, 2] + 0.4 * arms[:, :, 1]).sum(1))
    single = np.column_stack([1.0 - raised.sum(1), raised])
    return np.column_stack([single * (1.0 - both[:, None]), both])


def samples(sex, item, bow):
    poses = fitting_poses(sex, item, "draw" if bow else "stock")
    if not bow:
        return poses, arm_weights(sex, poses, False)
    clips = [(poses, np.ones(len(poses))), *bow_sweeps(sex, item)]
    poses = np.vstack([m for m, _ in clips])
    draw = np.concatenate([w for _, w in clips])
    # Below this influence the travel shape owns the shoulder.
    active = draw > 0.045
    poses = poses[active]
    return poses, arm_weights(sex, poses, True) * draw[active, None]


class Sleeves:
    def __init__(self, sex, item, joints, weights, u, s, stations):
        self.sex, self.item = sex, item
        self.joints, self.weights = joints, weights
        self.u, self.s, self.stations = u, s, stations
        self.faces = yoke_faces(stations)
        self.radial = normal_direction(stations)

    def shell(self, p):
        return lined_shell(
            p, self.joints, self.weights, self.u, self.s, self.stations, True
        )

    def ease(self, panels):
        return np.stack(
            [
                relieve_folds(
                    p, self.joints, self.weights, self.u, self.s, self.stations, True
                )
                for p in panels
            ]
        )

    def unfold(self, panels):
        """A rolled edge can curl under when the sleeve lifts it from below."""
        for i, panel in enumerate(panels):
            outer, inner = self.shell(panel)
            normals = ((outer - inner) / 0.0034).reshape(-1, 3)[self.faces]
            a, b = [
                face_normals(side.reshape(-1, 3), self.faces) for side in (outer, inner)
            ]
            if (
                min((n[:, None] * normals).sum(-1).min() for n in (a, b)) < 0.053
                or (a * b).sum(-1).min() < 0.053
            ):
                panels[i] = self.ease([panel])[0]
        return panels

    def lift_at_vertices(self, pressure_map, shares):
        change = np.zeros((shares.shape[1], self.u.size))
        for k in range(len(change)):
            peak = (pressure_map * shares[:, k, None]).max(0)
            np.maximum.at(change[k], self.faces, peak[:, None])
        return change.reshape((len(change), *self.u.shape))

    def fit(self, base, travel=None):
        bow = travel is not None
        poses, weights = samples(self.sex, self.item, bow)
        selected = posture_indices(self.sex, poses, 75 if bow else 82)
        u, stations = self.u, self.stations
        # Raise the free edge up and back, rolling over the shoulder.
        # Keep the neck opening when the elbow crosses in front of it.
        axis = np.zeros_like(base)
        axis[:, :, 0] = -0.095 * np.sign(u)
        axis[:, :, 1] = 1.0
        axis[:, :, 2] = -0.155
        front = fade(0.15, 0.244, stations) * fade(0.28, 0.57, abs(u))
        free = fade(0.03, 0.179, stations) * fade(0.12, 0.50, abs(u))
        # At a shallow crossing an almost tangent triangle can ask for
        # an arbitrary lift. Limit the displacement by the length of the tab.
        room = (
            0.012 + 0.092 * front + 0.024 * fade(0.29, 0.33, stations)
            if bow
            else 0.055 + 0.077 * free
        )
        summit = max(base[:, :, 1].max(), 1.578 if self.item else 1.510) + 0.008

        def bound(p):
            delta = p - base
            distance = np.linalg.norm(delta, axis=-1)
            p = (
                base
                + delta
                * np.minimum(1.0, room / np.maximum(distance, 1.0e-7))[..., None]
            )
            excess = np.maximum(0.0, p[:, :, :, 1] - summit)
            p[:, :, :, 1] -= smooth(maximum_filter(excess, (1, 3, 3)), (0, 0.99, 1.0))
            return p

        def contact(ids, direction):
            patch = Contact(
                self.sex,
                self.item,
                poses[ids],
                "all",
                self.joints,
                self.weights,
                self.faces,
                direction,
            )
            return patch, weights[ids]

        def test(sample, panels, gap):
            patch, mix = sample
            surfaces = [self.shell(p) for p in panels]
            if bow:
                # Skinning is linear. Sample the shared travel pose as
                # well, but let only the bow shapes respond to pressure.
                surfaces.append(self.shell(travel))
                mix = np.column_stack([mix, 1.0 - mix.sum(1)])
            hits = []
            for side in (0, 1):
                layer = sum(
                    weight[:, None, None] * patch.move(shell[side])
                    for weight, shell in zip(mix.T, surfaces, strict=True)
                )
                hits.append(
                    pressure(layer, patch.faces, *patch.surface, patch.axes, gap)
                )
            return np.maximum(*hits)

        def lift(p, ids, direction, mask, attempts):
            sample = contact(ids, direction)
            amounts = sample[1]
            factors = amounts.copy()
            if not bow:
                # Leave most of the lift on the raised shapes.
                factors[:, 0] *= 0.45
            share = factors / (amounts * factors).sum(1).clip(0.075)[:, None]
            for iteration in range(attempts):
                h = test(sample, p, 0.00065)
                if h.max() < 0.00006:
                    break
                change = self.lift_at_vertices(h, share)
                if bow:
                    change *= mask
                broad = smooth(maximum_filter(change, (1, 3, 4)), (0, 1.55, 1.45))
                close = smooth(change, (0, 0.96, 1.1))
                spread = 0.8 * broad + 0.3 * close + 0.22 * change
                p = bound(p + direction * (spread.clip(0, 0.016) * mask)[..., None])
                if iteration in (4, 9, 13):
                    p = self.ease(p)
            return p

        def settle(p):
            # Press back against the outfit. Share each contact between
            # the shapes in proportion to its weight in the actual pose.
            direction = self.radial.copy()
            direction[:, :, 0] = np.sign(u) * 0.075 * fade(0.12, 0.29, stations)
            direction = unit(direction)
            mask = (
                front
                if bow
                else fade(0.065, 0.162, stations) * fade(0.27, 0.54, abs(u))
            )
            active = np.flatnonzero(mask.ravel() > 0.0)
            sample = contact(selected, direction)
            mix = sample[1]
            shares = mix / np.sum(mix**2, axis=1).clip(0.075)[:, None]
            steps = 24 if bow else 33
            for tick in range(steps + 2):
                drop = (
                    0.0032 * fade(steps + 1, steps - 6, tick) if tick < steps else 0.0
                )
                curve = smooth(p, (0, 0.98, 0.98, 0), mode="nearest") - p
                bend = (curve * direction).sum(-1)
                trial = p + direction * (mask * (0.65 * bend - drop))[..., None]
                h = test(sample, trial, 0.00107)
                change = np.zeros((len(p), u.size))
                need = np.zeros((len(mix), u.size))
                np.maximum.at(
                    need,
                    (np.arange(len(mix))[:, None, None], self.faces[None]),
                    h[:, :, None],
                )
                for _ in range(4):
                    delta = need[:, active] - mix @ change[:, active]
                    high = delta.argmax(0)
                    rise = (
                        shares[high]
                        * np.maximum(0.0, delta[high, np.arange(len(active))])[:, None]
                    )
                    change[:, active] += rise.T
                    if rise.max() < 0.0001:
                        break
                z = change.reshape((len(p), *u.shape))
                narrow = smooth(z, (0, 0.96, 0.84))
                broad = smooth(maximum_filter(z, (1, 3, 3)), (0, 1.47, 1.64))
                height = (0.49 * z + 0.42 * narrow + 0.20 * broad).clip(0, 0.007)
                if bow:
                    height *= mask
                p = bound(trial + direction * height[..., None])
                if tick in (11, 22, steps - 1):
                    p = self.ease(p)
            return p

        mask = front if bow else free
        panels = np.repeat(base[None], weights.shape[1], axis=0)
        panels = lift(panels, selected, axis, mask, 15)
        panels = self.ease(settle(panels))
        panels = self.ease(lift(panels, selected, axis, mask, 7))

        def missed(p, direction, gap, threshold):
            demand = np.vstack(
                [
                    test(contact(slice(k, k + 112), direction), p, gap)
                    for k in range(0, len(poses), 112)
                ]
            )
            # The worst contact at each triangle may occur between two
            # fitting samples. Keep the poses responsible for the most hits.
            active = demand.max(0) > threshold
            indices, counts = np.unique(demand[:, active].argmax(0), return_counts=True)
            return indices[np.argsort(-counts)]

        # Check the frames between the fitting samples, including the
        # fastest turns. Change direction at the steep edge of the collar.
        for iteration in range(4):
            if iteration == 1:
                axis = self.radial.copy()
                if bow:
                    axis[:, :, 0] = (
                        np.sign(u)
                        * 0.79
                        * fade(0.24, 0.48, abs(u))
                        * fade(0.235, 0.196, stations)
                    )
                    axis = unit(axis)
                mask = fade(0.01, 0.077, stations)
            active = missed(panels, axis, 0.00005, 0.00005)[:64]
            if not len(active):
                break
            if iteration == 3:
                axis[:, :, 0] = np.sign(u) * (1.24 if bow else 0.69)
                axis = unit(axis)
            panels = self.ease(lift(panels, active, axis, mask, 11))

        # At a tall collar the guard on the tab's height can push the lining
        # back inside a raised plate. Give only the remaining contacts room,
        # spreading their relief around the collar and onto the upper back.
        # The stock-hand sleeve clears on the inside of the moving arm.
        start = self.unfold(panels).copy()
        free = fade(-0.26, -0.15, stations)
        lateral = np.sign(u) * fade(0.205, 0.303, stations)
        for lean in (0.22, 0.52, -0.86):
            axis = self.radial.copy()
            axis[:, :, 1] += 0.15
            axis[:, :, 0] = lateral * (lean if bow else -2.5)
            axis = unit(axis)
            active = missed(panels, axis, 0.000085, 0.000032)[:48]
            if not len(active):
                break
            sample = contact(active, axis)
            mix = sample[1]
            share = mix / (mix**2).sum(1).clip(0.075)[:, None]
            for tick in range(11):
                h = test(sample, panels, 0.00022)
                if h.max() < 0.000032:
                    break
                rise = self.lift_at_vertices(h, share).clip(0.0, 0.006)
                broad = smooth(maximum_filter(rise, (1, 3, 4)), (0, 1.78, 1.78))
                shift = 1.12 * broad + 0.12 * smooth(rise, (0, 1.0, 1.0))
                trial = panels + axis * (shift * free)[..., None]
                if np.max(np.linalg.norm(trial - start, axis=-1)) > 0.066:
                    break
                panels = self.unfold(trial) if tick in (3, 7) else trial
            panels = self.unfold(panels)
        if not bow:
            return panels

        # Near the ends of a draw the travel drape supplies most of the
        # surface. Correcting a 1 mm contact on a pose with 8% influence
        # would push that pose over a centimeter away at full weight.
        # Relieve the travel surface locally instead. Leave the fasteners
        # until all three surfaces have their final positions.
        edges = np.flatnonzero(weights.sum(axis=1) < 0.25)
        if len(edges):
            sample = contact(edges, self.radial)
            influence = 1.0 - sample[1].sum(axis=1)
            if test(sample, panels, 0.0).max() > 0.0:
                for _ in range(6):
                    h = test(sample, panels, 0.00024)
                    if h.max() < 0.000035:
                        break
                    rise = self.lift_at_vertices(h, 1.0 / influence[:, None])[0]
                    rise = rise.clip(0.0, 0.003)
                    broad = smooth(maximum_filter(rise, (3, 5)), (1.7, 1.7))
                    shift = 1.08 * broad + 0.19 * smooth(rise, (0.87, 0.87))
                    travel = travel + self.radial * shift[..., None]
                if test(sample, panels, 0.0).max() > 0.0:
                    raise ValueError("Travel lining still catches during a draw")
        return (*panels, travel)
