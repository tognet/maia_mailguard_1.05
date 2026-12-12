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

        // ---- Mail lists: "set all to", the filter and the running counts.
        // The choices themselves are plain radio buttons and need none of
        // this.
        var table = document.querySelector(".mail-table");
        if (table && table.tBodies.length) {
            var rows = table.tBodies[0].rows;
            var filter = document.querySelector("[data-mail-filter]");
            var filterNote = document.querySelector("[data-filter-note]");

            var countChoices = function () {
                var totals = { spam: 0, ham: 0, "delete": 0 };
                var checked = table.querySelectorAll("tbody tr:not([hidden]) input[type=radio]:checked");
                for (var i = 0; i < checked.length; i++) {
                    if (totals.hasOwnProperty(checked[i].value)) {
                        totals[checked[i].value]++;
                    }
                }
                var places = document.querySelectorAll("[data-count]");
                for (var j = 0; j < places.length; j++) {
                    places[j].textContent = totals[places[j].getAttribute("data-count")];
                }
                // the number of items on the confirm button: those shown
                var shown = document.querySelector("[data-confirm-count]");
                if (shown) {
                    shown.textContent = totals.spam + totals.ham + totals["delete"];
                }
            };

            // Rows that do not match the filter are hidden and left out of
            // what is sent, so confirming acts on the rows shown only.
            var applyFilter = function () {
                var words = filter ? filter.value.toLowerCase().replace(/^\s+|\s+$/g, "") : "";
                var hiddenRows = 0;
                for (var i = 0; i < rows.length; i++) {
                    var cells = rows[i].querySelectorAll(".c-from, .c-to, .c-subject");
                    var text = "";
                    for (var c = 0; c < cells.length; c++) {
                        text += " " + cells[c].textContent.toLowerCase();
                    }
                    var show = words === "" || text.indexOf(words) !== -1;
                    rows[i].hidden = !show;
                    var inputs = rows[i].querySelectorAll("input");
                    for (var k = 0; k < inputs.length; k++) {
                        inputs[k].disabled = !show;
                    }
                    if (!show) {
                        hiddenRows++;
                    }
                }
                if (filterNote) {
                    filterNote.hidden = hiddenRows === 0;
                }
                countChoices();
            };

            document.addEventListener("click", function (event) {
                var button = event.target.closest ? event.target.closest("[data-set-all]") : null;
                if (!button) {
                    return;
                }
                var value = button.getAttribute("data-set-all");
                var radios = table.querySelectorAll("tbody tr:not([hidden]) input[type=radio]");
                for (var i = 0; i < radios.length; i++) {
                    if (radios[i].value === value) {
                        radios[i].checked = true;
                    }
                }
                countChoices();
            });
            table.addEventListener("change", countChoices);
            if (table.closest("form")) {
                table.closest("form").addEventListener("reset", function () {
                    window.setTimeout(countChoices, 0);
                });
            }
            if (filter) {
                filter.addEventListener("input", applyFilter);
            }
            // Also when the page is shown again by the Back button, which
            // can bring back earlier choices and filter text.
            window.addEventListener("pageshow", applyFilter);
            applyFilter();
        }

        // ---- Mail viewer: the message being read is brought into view in
        // the list beside it.
        var readerList = document.querySelector(".reader-list");
        var readerCurrent = readerList ? readerList.querySelector("[aria-current]") : null;
        if (readerCurrent && readerList.scrollHeight > readerList.clientHeight) {
            readerList.scrollTop = readerCurrent.offsetTop - readerList.clientHeight / 2 + readerCurrent.offsetHeight / 2;
        }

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
