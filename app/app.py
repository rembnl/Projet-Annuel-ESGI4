from flask import Flask, render_template, request
import subprocess, socket

app = Flask(__name__)

@app.route("/", methods=["GET", "POST"])
def index():

    container_id = socket.gethostname()

    if request.method == "POST":

        ip = request.form["ip"]
        username = request.form["username"]
        password = request.form["password"]
        sudo_password = request.form["sudo_password"]
        service = request.form["service"]

        if service == "apache":
            playbook = "Ansible/playbook/install_apache.yml"
        else:
            playbook = "Ansible/playbook/install_nginx.yml"

        # Exécution du playbook Ansible
        cmd = [
        "ansible-playbook",
        "-i",
        f"{ip},",
        playbook,
        "-u",
        username,
        "--extra-vars",
        f"ansible_password={password} ansible_become_password={sudo_password}",
         "-e",
        "ansible_ssh_common_args='-o StrictHostKeyChecking=no'"
        ]

        result = subprocess.run(
            cmd,
            capture_output=True,
            text=True
        )

        return render_template(
            "result-ansible.html",
            output=result.stdout,
            error=result.stderr
        )

    return render_template("index.html", container_id=container_id)


@app.route("/stress_cpu")
def stress_cpu():
    subprocess.Popen(["stress", "--cpu", "4", "--timeout", "30"])
    return "", 204


@app.route("/stress_ram")
def stress_ram():
    subprocess.Popen(["stress", "--vm", "2", "--vm-bytes", "512M", "--timeout", "30"])
    return "", 204


if __name__ == "__main__":
    app.run(host="0.0.0.0",port=5000,debug=True)
