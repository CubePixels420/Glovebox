using System;
using System.Reflection;
using BepInEx;
using UnityEngine;

namespace GloveboxHotDog {
    [BepInPlugin("glovebox.hotdog", "Hot Dog", "1.0.0")]
    public class Plugin : BaseUnityPlugin {
        void Awake() {
            // Keep the runner alive across scene changes, like Glovebox.Menu.
            var go = new GameObject("Glovebox Hot Dog");
            DontDestroyOnLoad(go);
            go.AddComponent<HotDog>();
        }
    }

    public class HotDog : MonoBehaviour {
        FieldInfo singleton, player, active, paused, cameraField;
        Transform food;
        Camera view;
        Quaternion previous;
        Vector2 angle, speed;
        readonly Material[] colors = new Material[3];

        void Start() {
            var game = Type.GetType("mainscript, Assembly-CSharp");
            if (game != null) {
                singleton = game.GetField("s");
                player = game.GetField("player");
                paused = game.GetField("pauseMenuOpen");
                if (player != null) {
                    active = player.FieldType.GetField("pissing");
                    cameraField = player.FieldType.GetField("mainCam");
                }
            }
            if (singleton == null || !singleton.IsStatic || active == null || active.FieldType != typeof(bool)) {
                Debug.LogWarning("Hot Dog needs the Unity beta of The Long Drive. Missing player state.");
                enabled = false;
            }
        }

        void LateUpdate() {
            var game = singleton.GetValue(null) as Component;
            var p = game == null ? null : player.GetValue(game) as Component;
            Camera cam = null;
            if (p != null && (bool)active.GetValue(p) && Time.timeScale > 0 &&
                (paused == null || !(bool)paused.GetValue(game))) {
                if (cameraField != null) cam = cameraField.GetValue(p) as Camera;
                if (cam == null || !cam.isActiveAndEnabled) cam = Camera.main;
            }
            if (cam == null) {
                if (food != null && food.gameObject.activeSelf) food.gameObject.SetActive(false);
                view = null;
                return;
            }
            if (food == null) Build();
            var rotation = cam.transform.rotation;
            if (view != cam || !food.gameObject.activeSelf) {
                view = cam;
                previous = rotation;
                angle = Vector2.zero;
                speed = new Vector2(0, 150);
                food.gameObject.SetActive(true);
            }
            var delta = (Quaternion.Inverse(previous) * rotation).eulerAngles;
            previous = rotation;
            float dt = Mathf.Min(Time.deltaTime, .05f);
            var turn = new Vector2(Mathf.DeltaAngle(0, delta.y), Mathf.DeltaAngle(0, delta.x));
            speed -= Vector2.ClampMagnitude(turn, 25) * 12;
            // Damped spring with bounded steps for low frame rates.
            while (dt > 0) {
                float h = Mathf.Min(.01f, dt);
                speed -= (angle * 135 + speed * 10) * h;
                angle = Vector2.ClampMagnitude(angle + speed * h, 35);
                dt -= h;
            }
            float depth = Mathf.Max(.42f, cam.nearClipPlane * 1.65f);
            var pos = new Vector3(.74f + angle.x * .002f, .20f - angle.y * .002f, depth);
            food.position = cam.ViewportToWorldPoint(pos);
            float height = Vector3.Distance(food.position, cam.ViewportToWorldPoint(pos + Vector3.up));
            food.localScale = Vector3.one * Mathf.Min(height * Mathf.Min(cam.aspect, 1.6f) * .215f, depth * .64f);
            food.rotation = rotation * Quaternion.Euler(-40 + angle.y, -15 + angle.x, 12 + angle.x * .7f);
        }

        void Build() {
            food = new GameObject("Mustard Special").transform;
            food.SetParent(transform, false);
            food.gameObject.SetActive(false);
            Color[] palette = { new Color(1f,.56f,.16f), new Color(.84f,.16f,.05f), new Color(1f,.84f,.02f) };
            for (int i = 0; i < 3; i++) {
                var shader = Shader.Find("Standard");
                if (shader == null) shader = Shader.Find("Unlit/Color");
                colors[i] = new Material(shader) { color = palette[i] };
            }
            for (int side = -1; side <= 1; side += 2)
                Link("Bun", new Vector3(-.32f,0,side*.104f), new Vector3(.32f,0,side*.104f), .215f, 0);
            Link("Frank", new Vector3(-.41f,.095f,0), new Vector3(.41f,.095f,0), .18f, 1);
            Vector3 last = Vector3.zero;
            for (int i = 0; i <= 12; i++) {
                var point = new Vector3(-.36f + i*.06f, .179f, i%2 == 0 ? -.038f : .038f);
                if (i > 0) Link("Mustard", last, point, .03f, 2);
                last = point;
            }
        }

        void Link(string label, Vector3 a, Vector3 b, float width, int color) {
            var part = GameObject.CreatePrimitive(PrimitiveType.Capsule);
            part.name = label;
            var col = part.GetComponent<Collider>();
            col.enabled = false;
            Destroy(col);
            var tr = part.transform;
            tr.SetParent(food, false);
            tr.localPosition = (a+b)*.5f;
            tr.localRotation = Quaternion.FromToRotation(Vector3.up, b-a);
            tr.localScale = new Vector3(width, ((b-a).magnitude + width)*.5f, width);
            var render = part.GetComponent<Renderer>();
            render.sharedMaterial = colors[color];
            render.shadowCastingMode = UnityEngine.Rendering.ShadowCastingMode.Off;
        }

        void OnDestroy() {
            foreach (var mat in colors) if (mat != null) Destroy(mat);
        }
    }
}
