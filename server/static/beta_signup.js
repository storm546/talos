(function () {
  "use strict";

  // The invite token lives only in the URL fragment, which the browser never sends to the server.
  // Read it once, keep it in this closure, and remove it from the address bar.
  var invite = (location.hash || "").replace(/^#/, "");
  if (window.history && history.replaceState) {
    history.replaceState(null, "", location.pathname + location.search);
  }

  var form = document.getElementById("beta-form");
  var submit = document.getElementById("beta-submit");
  var errorBox = document.getElementById("beta-errors");
  var errorList = document.getElementById("beta-error-list");
  var invalidNote = document.getElementById("beta-invalid");
  var minorNote = document.getElementById("beta-minor-note");
  var consentBox = document.getElementById("beta-consent");
  var done = document.getElementById("beta-done");

  // Server issues invite codes as base64url of 32 random bytes: exactly 43 characters.
  var INVITE_PATTERN = /^[A-Za-z0-9_-]{43}$/;
  var PASSWORD_MIN = 8;
  var EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

  var fieldErrors = {
    name: document.getElementById("beta-name-error"),
    email: document.getElementById("beta-email-error"),
    password: document.getElementById("beta-password-error"),
    age: document.getElementById("beta-age-error")
  };

  function setFieldError(key, message) {
    var span = fieldErrors[key];
    span.textContent = message || "";
    span.hidden = !message;
    var control = key === "age" ? null : document.getElementById("beta-" + key);
    if (control) {
      control.setAttribute("aria-invalid", message ? "true" : "false");
    }
  }

  function clearFieldErrors() {
    Object.keys(fieldErrors).forEach(function (key) {
      setFieldError(key, "");
    });
  }

  function showSummary(messages) {
    errorList.textContent = "";
    messages.forEach(function (message) {
      var item = document.createElement("li");
      item.textContent = message;
      errorList.appendChild(item);
    });
    errorBox.hidden = messages.length === 0;
    if (messages.length) {
      errorBox.focus();
    }
  }

  function selectedAge() {
    var checked = form.querySelector('input[name="under_18"]:checked');
    return checked ? checked.value : null;
  }

  function showInvalidInvite(message) {
    invalidNote.textContent = message;
    invalidNote.hidden = false;
    form.hidden = true;
  }

  if (!INVITE_PATTERN.test(invite)) {
    showInvalidInvite("This invite link is missing its code or the code is not valid. Open the full link from your invitation.");
    return;
  }

  // Under-18 testers can join. Their consent is recorded by staff, so the adult control is locked and cleared.
  form.addEventListener("change", function (event) {
    if (event.target && event.target.name === "under_18") {
      var minor = event.target.value === "true";
      minorNote.hidden = !minor;
      consentBox.disabled = minor;
      if (minor) {
        consentBox.checked = false;
      }
    }
  });

  function validate() {
    var messages = [];
    var name = form.elements.name.value.trim();
    var email = form.elements.email.value.trim();
    var password = form.elements.password.value;
    var age = selectedAge();

    clearFieldErrors();

    if (!name) {
      setFieldError("name", "Enter your name.");
      messages.push("Enter your name.");
    }
    if (!EMAIL_PATTERN.test(email)) {
      setFieldError("email", "Enter a valid email address.");
      messages.push("Enter a valid email address.");
    }
    // Server counts password length in code points, so count the same way here.
    if (!password) {
      setFieldError("password", "Enter a password.");
      messages.push("Enter a password.");
    } else if (Array.from(password).length < PASSWORD_MIN) {
      setFieldError("password", "Use at least 8 characters for your password.");
      messages.push("Use at least 8 characters for your password.");
    }
    if (age === null) {
      setFieldError("age", "Choose whether you are 18 or older.");
      messages.push("Choose whether you are 18 or older.");
    }

    return { messages: messages, name: name, email: email, password: password, age: age };
  }

  function serverMessage(status) {
    if (status === 409) {
      setFieldError("email", "An account with this email already exists. Sign in with it, or use a different email.");
      return "An account with this email already exists. Sign in with it, or use a different email.";
    }
    if (status === 404 || status === 403 || status === 410) {
      showInvalidInvite("This invite has already been used or has expired. Ask for a new invite.");
      invite = "";
      return null;
    }
    if (status === 400 || status === 422) {
      return "Check your details and try again.";
    }
    return "Something went wrong. Try again in a moment.";
  }

  form.addEventListener("submit", function (event) {
    event.preventDefault();
    showSummary([]);

    var result = validate();
    if (result.messages.length) {
      showSummary(result.messages);
      return;
    }

    submit.disabled = true;
    fetch("/api/auth/beta/signup", {
      method: "POST",
      credentials: "same-origin",
      headers: { "Content-Type": "application/json", "Accept": "application/json" },
      body: JSON.stringify({
        invite: invite,
        name: result.name,
        email: result.email,
        password: result.password,
        under_18: result.age === "true",
        consent: result.age === "false" && consentBox.checked
      })
    }).then(function (response) {
      if (response.ok) {
        invite = "";
        form.reset();
        form.hidden = true;
        done.hidden = false;
        done.querySelector("[role=status]").focus();
        return;
      }
      var message = serverMessage(response.status);
      showSummary(message ? [message] : []);
      submit.disabled = false;
    }).catch(function () {
      showSummary(["Something went wrong. Check your connection and try again."]);
      submit.disabled = false;
    });
  });
})();
