/*
 * Maia Mailguard: the script shared by all themes. No library is needed.
 *
 * It is loaded in <head>, so that the light or dark colours are chosen
 * before the page is drawn.
 */
(function () {
    "use strict";

    // ---- Light, dark or auto -------------------------------------------
    //
    // The choice is kept in this browser only ("light" or "dark"; nothing
    // stored means auto, which follows the device). The colours in use are
    // put on <html> as data-mode="light" or data-mode="dark".

    var KEY = "maia-mode";
    var root = document.documentElement;
    var darkQuery = window.matchMedia ? window.matchMedia("(prefers-color-scheme: dark)") : null;

    function storedChoice() {
        try {
            var value = window.localStorage.getItem(KEY);
            return (value === "light" || value === "dark") ? value : "auto";
        } catch (e) {
            return "auto";
        }
    }

    function storeChoice(choice) {
        try {
            if (choice === "auto") {
                window.localStorage.removeItem(KEY);
            } else {
                window.localStorage.setItem(KEY, choice);
            }
        } catch (e) {
            // Storage is not available: the choice lasts for this page only.
        }
    }

    function markButtons(choice) {
        var buttons = document.querySelectorAll("[data-set-mode]");
        for (var i = 0; i < buttons.length; i++) {
            var on = buttons[i].getAttribute("data-set-mode") === choice;
            buttons[i].setAttribute("aria-pressed", on ? "true" : "false");
        }
    }

    function applyChoice(choice) {
        var mode = choice;
        if (choice === "auto") {
            mode = (darkQuery && darkQuery.matches) ? "dark" : "light";
        }
        root.setAttribute("data-mode", mode);
        markButtons(choice);
    }

    var choice = storedChoice();
    applyChoice(choice);

    if (darkQuery) {
        var deviceChanged = function () {
            if (choice === "auto") {
                applyChoice("auto");
            }
        };
        if (darkQuery.addEventListener) {
            darkQuery.addEventListener("change", deviceChanged);
        } else if (darkQuery.addListener) {
            darkQuery.addListener(deviceChanged);
        }
    }

    document.addEventListener("DOMContentLoaded", function () {
        markButtons(choice);

        document.addEventListener("click", function (event) {
            var target = event.target;
            if (!target || !target.closest) {
                return;
            }

            // The light / dark / auto buttons
            var modeButton = target.closest("[data-set-mode]");
            if (modeButton) {
                choice = modeButton.getAttribute("data-set-mode");
                if (choice !== "light" && choice !== "dark") {
                    choice = "auto";
                }
                storeChoice(choice);
                applyChoice(choice);
                return;
            }

            // The Menu button shown on narrow screens
            var toggle = target.closest("[data-menu-toggle]");
            if (toggle) {
                var head = toggle.closest(".app-head");
                if (head) {
                    var open = !head.hasAttribute("data-menu-open");
                    if (open) {
                        head.setAttribute("data-menu-open", "");
                    } else {
                        head.removeAttribute("data-menu-open");
                    }
                    toggle.setAttribute("aria-expanded", open ? "true" : "false");
                }
            }
        });

        // ---- Login form: the difference between the server's clock and
        // this browser's, in seconds, sent along with the login.
        var forms = document.querySelectorAll("form[data-server-time]");
        for (var i = 0; i < forms.length; i++) {
            var serverTime = parseInt(forms[i].getAttribute("data-server-time"), 10);
            var field = forms[i].elements["offset"];
            if (field && !isNaN(serverTime)) {
                var now = new Date();
                var clientTime = Math.floor((now.getTime() + now.getTimezoneOffset() * 60 * 1000) / 1000);
                field.value = serverTime - clientTime;
            }
        }
    });
})();
