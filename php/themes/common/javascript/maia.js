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

        // ---- Allow/Block list: the account's rules can be searched, shown
        // by kind, and a long list opens a step at a time. All of it is
        // done here in the page; without the script every rule is shown.
        var wbList = document.querySelector("[data-wb-list]");
        if (wbList && wbList.querySelector("tbody")) {
            var wbRows = wbList.querySelectorAll("tbody tr");
            var wbFind = wbList.querySelector("[data-wb-find]");
            var wbKinds = wbList.querySelectorAll("input[name=wbshow]");
            var wbMore = wbList.querySelector("[data-wb-more]");
            var wbCount = wbList.querySelector("[data-wb-count]");
            var wbNoMatch = wbList.querySelector("[data-wb-nomatch]");
            var wbShowing = wbList.getAttribute("data-wb-showing") || "";
            var wbStep = parseInt(wbList.getAttribute("data-wb-step"), 10) || 50;
            var wbLimit = wbStep;
            var wbKind = function () {
                for (var i = 0; i < wbKinds.length; i++) {
                    if (wbKinds[i].checked) {
                        return wbKinds[i].value;
                    }
                }
                return "all";
            };
            var wbApply = function () {
                var words = wbFind ? wbFind.value.replace(/^\s+|\s+$/g, "").toLowerCase() : "";
                var kind = wbKind();
                var matched = 0;
                var shown = 0;
                for (var i = 0; i < wbRows.length; i++) {
                    var address = wbRows[i].cells[0].textContent.toLowerCase();
                    var match = (kind === "all" || wbRows[i].getAttribute("data-rule") === kind)
                        && (words === "" || address.indexOf(words) !== -1);
                    if (match) {
                        matched++;
                    }
                    var show = match && matched <= wbLimit;
                    wbRows[i].hidden = !show;
                    if (show) {
                        shown++;
                        wbRows[i].setAttribute("data-stripe", shown % 2 ? "a" : "b");
                    }
                }
                if (wbMore) {
                    wbMore.hidden = shown >= matched;
                }
                if (wbCount) {
                    wbCount.textContent = wbShowing.replace("%1$d", shown).replace("%2$d", matched);
                }
                if (wbNoMatch) {
                    wbNoMatch.hidden = matched !== 0;
                }
            };
            // What was being looked at is kept over a change to a rule,
            // which loads the page again, and only over that.
            var wbSaved = null;
            try {
                wbSaved = JSON.parse(window.sessionStorage.getItem("maia-wb") || "null");
                window.sessionStorage.removeItem("maia-wb");
            } catch (e) {
                wbSaved = null;
            }
            if (wbSaved && typeof wbSaved === "object") {
                if (wbFind && typeof wbSaved.find === "string") {
                    wbFind.value = wbSaved.find;
                }
                for (var k = 0; k < wbKinds.length; k++) {
                    wbKinds[k].checked = wbKinds[k].value === wbSaved.kind;
                }
                if (wbKind() !== wbSaved.kind && wbKinds.length) {
                    wbKinds[0].checked = true;
                }
                if (wbSaved.limit > wbStep) {
                    wbLimit = wbSaved.limit;
                }
            }
            wbApply();
            // The rule just changed stays in view: if it no longer fits the
            // kind being shown, all kinds are shown; then, if need be, the
            // search is dropped and the whole list opened.
            var wbTarget = window.location.hash ? document.getElementById(window.location.hash.slice(1)) : null;
            if (wbTarget && wbList.contains(wbTarget)) {
                if (wbTarget.hidden && wbKinds.length) {
                    wbKinds[0].checked = true;
                    wbApply();
                }
                if (wbTarget.hidden && wbFind) {
                    wbFind.value = "";
                    wbApply();
                }
                if (wbTarget.hidden) {
                    wbLimit = wbRows.length;
                    wbApply();
                }
            }
            if (wbSaved && typeof wbSaved.y === "number") {
                window.scrollTo(0, wbSaved.y);
            }
            if (wbFind) {
                wbFind.addEventListener("input", function () {
                    wbLimit = wbStep;
                    wbApply();
                });
            }
            for (var j = 0; j < wbKinds.length; j++) {
                wbKinds[j].addEventListener("change", function () {
                    wbLimit = wbStep;
                    wbApply();
                });
            }
            if (wbMore) {
                wbMore.querySelector("button").addEventListener("click", function () {
                    wbLimit += wbStep;
                    wbApply();
                });
            }
            var wbForm = wbList.querySelector("form");
            if (wbForm) {
                wbForm.addEventListener("submit", function () {
                    try {
                        window.sessionStorage.setItem("maia-wb", JSON.stringify({
                            find: wbFind ? wbFind.value : "",
                            kind: wbKind(),
                            limit: wbLimit,
                            y: window.scrollY
                        }));
                    } catch (e) {
                        // No storage: the page simply starts from the top.
                    }
                });
            }
            window.addEventListener("pageshow", function (event) {
                if (event.persisted) {
                    wbApply();
                }
            });
        }

        // ---- Allow/Block list: the administrators' rules show their first
        // few, with a button for the rest.
        var wbShort = document.querySelectorAll("table[data-wb-first]");
        for (var t = 0; t < wbShort.length; t++) {
            (function (table) {
                var first = parseInt(table.getAttribute("data-wb-first"), 10) || 8;
                var rows = table.querySelectorAll("tbody tr");
                if (rows.length <= first) {
                    return;
                }
                for (var i = first; i < rows.length; i++) {
                    rows[i].hidden = true;
                }
                var button = document.createElement("button");
                button.type = "button";
                button.className = "link-button";
                button.textContent = table.getAttribute("data-wb-all") || "";
                button.addEventListener("click", function () {
                    for (var i = 0; i < rows.length; i++) {
                        rows[i].hidden = false;
                    }
                    button.parentNode.removeChild(button);
                });
                table.parentNode.insertBefore(button, table.nextSibling);
            })(wbShort[t]);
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
