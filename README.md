# NT542 · Kiểm tra và khắc phục cấu hình Apache theo CIS Benchmark

Dự án dùng Ansible để chạy các script Bash trên nhiều máy chủ Apache HTTP Server, tổng hợp kết quả vào CSV và đề xuất lệnh khắc phục theo từng máy. Môi trường lab dùng Amazon Linux 2023 với Apache `httpd`.

Phiên bản hiện tại có **20 mục CIS có cả script kiểm tra và script khắc phục**, bao gồm mô-đun Apache, tài khoản dịch vụ, quyền tệp và các thiết lập bảo mật HTTP. Tên, mức và loại của từng mục được tra từ [`cis_catalog.json`](cis_catalog.json). Phạm vi kiểm tra thực tế được xác định bởi các script trong [`scripts/audit/`](scripts/audit/).

## Kiến trúc lab

```text
Internet ── HTTP ──> loadbalancer (Apache reverse proxy, subnet công khai)
                         ├──> webserver1 (Apache, subnet riêng)
                         └──> webserver2 (Apache, subnet riêng)

Máy chạy Ansible ── SSH ──> loadbalancer ── ProxyJump ──> webserver1, webserver2
```

CloudFormation tạo một VPC, ba EC2 instance và một NAT Gateway dùng chung để hai subnet riêng truy cập Internet. Ansible quản lý cả ba máy.

## Yêu cầu và thiết lập

- Máy điều khiển có Ansible, OpenSSH và collection `community.general`.
- Máy đích có Python 3, Bash, Apache `httpd` và tài khoản SSH có quyền `sudo`. Các script dùng bố cục cấu hình Apache của môi trường Amazon Linux 2023.
- Nếu dựng lab AWS, cần quyền triển khai CloudFormation, một EC2 key pair có sẵn trong region và khóa riêng tương ứng. AWS CLI cần thiết nếu dùng script tạo cấu hình SSH đi kèm.

Chạy từ thư mục gốc của repo:

```bash
ansible-galaxy collection install community.general
```

### Dựng lab trên AWS

1. Tạo stack từ [`infrastructure/template.yaml`](infrastructure/template.yaml). Chọn `KeyName` khớp với EC2 key pair và đặt `SSHLocation` thành CIDR của máy điều khiển, ví dụ địa chỉ IP công khai của bạn với hậu tố `/32`.
2. Sau khi stack tạo xong, lấy `LoadBalancerPublicIp`, `Worker1PrivateIp` và `Worker2PrivateIp` trong tab **Outputs**. Mở `WebsiteURL` để kiểm tra trang web qua reverse proxy.
3. Tạo các alias SSH sau và thay phần giữ chỗ bằng giá trị thực tế. Hai IP riêng trong ví dụ là giá trị của template.

```sshconfig
Host loadbalancer
    HostName <LoadBalancerPublicIp>
    User ec2-user
    IdentityFile ~/.ssh/<ten-khoa>.pem

Host webserver1
    HostName 10.0.2.10
    User ec2-user
    IdentityFile ~/.ssh/<ten-khoa>.pem
    ProxyJump loadbalancer

Host webserver2
    HostName 10.0.3.10
    User ec2-user
    IdentityFile ~/.ssh/<ten-khoa>.pem
    ProxyJump loadbalancer
```

[`infrastructure/ssh_config.sh`](infrastructure/ssh_config.sh) cũng tạo các alias này, nhưng cố định region `us-east-1` và ghi đè toàn bộ `~/.ssh/config`. Nếu đã có máy chủ, cập nhật [`ansible/inventory.ini`](ansible/inventory.ini) và cấu hình SSH theo hạ tầng của bạn.

Kiểm tra Ansible kết nối được tới các máy trước khi audit:

```bash
ansible all -m ping
```

## Quy trình sử dụng

### 1. Kiểm tra cấu hình

Lưu báo cáo ban đầu để đối chiếu sau khi khắc phục:

```bash
ansible-playbook playbooks/audit.yaml -e report_file=baseline.csv
```

Để kiểm tra riêng hai mục trên nhóm máy chủ web:

```bash
ansible-playbook playbooks/audit.yaml -e target=webservers -e cis=2.2,4.1
```

### 2. Khắc phục các mục không đạt

Khi có mục `FAIL` và repo có script khắc phục tương ứng, audit in lệnh remediation. Kiểm tra danh sách máy và mục CIS trước khi chạy lệnh đó. Có thể chọn thủ công, ví dụ chỉ khắc phục mục `2.2` trên `webserver1`:

```bash
ansible-playbook playbooks/remediate.yaml -e target=webserver1 -e cis=2.2 -e report_file=remediation.csv
```

Playbook hiển thị phạm vi thay đổi và chờ nhập `yes`. Nhấn Enter để hủy. Khi mỗi máy cần xử lý các mục khác nhau, dùng biến `plan`:

```bash
ansible-playbook playbooks/remediate.yaml -e '{"plan":{"webserver1":["2.2"],"webserver2":["4.1"]}}'
```

### 3. Kiểm tra lại

```bash
ansible-playbook playbooks/audit.yaml -e report_file=after-remediation.csv
```

So sánh kết quả trước và sau theo cặp `Server` và `ID`. Dùng báo cáo audit sau cùng để xác nhận các mục đã chuyển sang `PASS`.

| Biến | Cách dùng |
| --- | --- |
| `target` | Tên máy, nhóm hoặc mẫu inventory. Mặc định là `all` cho audit và remediation. |
| `cis` | Một hoặc nhiều mã CIS, cách nhau bằng dấu phẩy. Mặc định là `all`, tức mọi mục có script tương ứng. |
| `plan` | Ánh xạ tên máy trong inventory tới danh sách mã CIS. Khi có `plan`, playbook lấy cả máy đích và mã CIS từ biến này. |
| `report_file` | Tên CSV được lưu trong `reports/`. Đường dẫn tương đối có thư mục, ví dụ `reports/run-01/audit.csv`, được tính từ gốc repo. Khi bỏ qua, playbook đặt tên báo cáo theo thời điểm chạy. |

## Báo cáo và kịch bản thử nghiệm

CSV ghi máy chủ, mã và tên mục CIS, mức, loại, trạng thái, thông báo, giá trị hiện tại và giá trị kỳ vọng. Audit ghi `PASS` hoặc `FAIL`. Remediation có thể ghi thêm `REMEDIATED` khi script báo đã áp dụng thay đổi.

| Kịch bản | Dữ liệu mẫu trong repo | Kết quả ghi nhận |
| --- | --- | --- |
| 1. Khắc phục từ cấu hình ban đầu | [Audit ban đầu](results/00_audit_baseline.csv) · [Khắc phục](results/scenario_1/01_remediate.csv) · [Kiểm tra lại](results/scenario_1/02_audit_after_remediate.csv) | 39 dòng `FAIL` ban đầu. Báo cáo kiểm tra lại ghi 39 dòng `PASS` trong phạm vi kiểm tra lại. |
| 2. Kiểm tra sau khi tạo sai lệch cấu hình | [Audit sau tạo lỗi](results/scenario_2/01_audit_after_inject.csv) · [Khắc phục](results/scenario_2/02_remediate.csv) · [Kiểm tra lại](results/scenario_2/03_audit_after_remediate.csv) | 21 dòng `FAIL` sau khi tạo lỗi và 21 dòng `PASS` trong lượt kiểm tra lại. |

Các số trên đếm dòng kết quả trên các máy. Để tái hiện kịch bản 1, chạy quy trình audit → remediation → audit. Kịch bản 2 thêm bước chạy [`playbooks/inject_cis_faults.yaml`](playbooks/inject_cis_faults.yaml) trên lab riêng trước khi audit. Playbook này yêu cầu `target` và chủ động thay đổi cấu hình Apache.

## Cấu trúc repo

```text
ansible.cfg                  Cấu hình Ansible
ansible/inventory.ini        Danh sách máy và nhóm
infrastructure/              Template CloudFormation và script cấu hình SSH
playbooks/                   Audit, remediation và tạo lỗi thử nghiệm
scripts/audit/               Script kiểm tra theo mã CIS
scripts/remediate/           Script khắc phục theo mã CIS
cis_catalog.json             Tên, mức và loại của các mục CIS
results/                     Báo cáo CSV của hai kịch bản
```

## Tham khảo

- [Ansible Lockdown · RHEL9 CIS Remediation](https://github.com/ansible-lockdown/RHEL9-CIS)
- [Ansible Lockdown · RHEL9 CIS Audit](https://github.com/ansible-lockdown/RHEL9-CIS-Audit)
- [DevSec Hardening · Ansible Collection](https://github.com/dev-sec/ansible-collection-hardening)
