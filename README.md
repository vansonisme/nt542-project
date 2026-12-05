# NT542 · Kiểm tra và khắc phục cấu hình Apache theo CIS Benchmark
 
Dự án dùng Ansible để chạy các script Bash trên nhiều máy chủ Apache HTTP Server, tổng hợp kết quả vào CSV và đề xuất lệnh khắc phục theo từng máy. Môi trường lab dùng Amazon Linux 2023 với Apache `httpd`, dựng bằng AWS CloudFormation.
 
## Mục lục
 
1. [Mục tiêu và phạm vi](#1-mục-tiêu-và-phạm-vi)
2. [Kiến trúc lab](#2-kiến-trúc-lab)
3. [Cấu trúc repo](#3-cấu-trúc-repo)
4. [Yêu cầu và thiết lập](#4-yêu-cầu-và-thiết-lập)
5. [Quy trình sử dụng](#5-quy-trình-sử-dụng)
6. [Các mục CIS đã triển khai](#6-các-mục-cis-đã-triển-khai)
7. [Cách hoạt động](#7-cách-hoạt-động)
8. [Kết quả thử nghiệm](#8-kết-quả-thử-nghiệm)
9. [Lưu ý an toàn](#9-lưu-ý-an-toàn)
10. [Dọn dẹp tài nguyên](#10-dọn-dẹp-tài-nguyên)
 
## 1. Mục tiêu và phạm vi
 
**Mục tiêu:** tự động hóa việc kiểm tra (audit) và khắc phục (remediation) cấu hình Apache HTTP Server theo CIS Benchmark, chạy đồng thời trên nhiều máy và xuất báo cáo CSV để đối chiếu trước và sau khi khắc phục.
 
**Phạm vi hiện tại:**
 
- **20 mục CIS** có đủ script kiểm tra và script khắc phục (xem [mục 6](#6-các-mục-cis-đã-triển-khai)).
- Hệ điều hành đích: Amazon Linux 2023, Apache `httpd` cài từ `dnf`, cấu hình nằm trong `/etc/httpd`.
- Ba máy trong lab: `loadbalancer`, `webserver1`, `webserver2`.
 
## 2. Kiến trúc lab
 
![Apache system architecture on AWS](https://github.com/user-attachments/assets/abdd5a84-bccb-4191-8b83-423be85a9429)
 
*Hình 1. Kiến trúc hệ thống Apache trên AWS.*
 
| Bước | Mô tả |
| :-: | --- |
| (1) | Người dùng triển khai template lên CloudFormation. |
| (2) | CloudFormation tạo VPC, các subnet và ba EC2 instance. |
| (3) | Hai web server ở private subnet đi ra Internet qua NAT Gateway (để cài Apache). |
| (4) | NAT Gateway chuyển tiếp lưu lượng ra Internet Gateway. |
| (5) | Internet Gateway kết nối với Internet. |
| (6) | Người dùng gửi HTTP request tới website. |
| (7) | Request đi qua Internet Gateway tới Load Balancer. |
| (8) | Load Balancer chuyển tiếp request tới Webserver 1 và Webserver 2. |
 
Hình trên mô tả luồng triển khai và luồng truy cập web. Luồng quản trị bằng Ansible (SSH qua `loadbalancer` bằng `ProxyJump`) được minh họa ở sơ đồ bên dưới.
 
```text
Internet ── HTTP ──> loadbalancer (Apache reverse proxy, subnet công khai)
                         ├──> webserver1 (Apache, subnet riêng)
                         └──> webserver2 (Apache, subnet riêng)
 
Máy chạy Ansible ── SSH ──> loadbalancer ── ProxyJump ──> webserver1, webserver2
```
 
CloudFormation tạo một VPC, ba EC2 instance và một NAT Gateway dùng chung để hai subnet riêng truy cập Internet. Ansible quản lý cả ba máy.
 
| Máy | Địa chỉ IP | Vai trò |
| --- | --- | --- |
| `loadbalancer` | Public IP, private `10.0.1.10` | Apache reverse proxy / load balancer |
| `webserver1` | `10.0.2.10` | Apache web server |
| `webserver2` | `10.0.3.10` | Apache web server |
 
## 3. Cấu trúc repo
 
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
 
## 4. Yêu cầu và thiết lập
 
- Máy điều khiển có Ansible, OpenSSH và collection `community.general`.
- Máy đích có Python 3, Bash, Apache `httpd` và tài khoản SSH có quyền `sudo`.
- Nếu dựng lab AWS, cần quyền triển khai CloudFormation, một EC2 key pair có sẵn trong region và khóa riêng `.pem` tương ứng. AWS CLI cần thiết nếu dùng script tạo cấu hình SSH đi kèm.
 
Chạy từ thư mục gốc của repo:
 
```bash
ansible-galaxy collection install community.general
```
 
### Dựng lab trên AWS
 
1. Cấu hình AWS credentials và kiểm tra:
 
```bash
aws sts get-caller-identity
```
 
   Với temporary credentials, cần khai báo cả `aws_session_token` trong `~/.aws/credentials`.
 
2. Kiểm tra EC2 key pair trong region `us-east-1`:
 
```bash
aws ec2 describe-key-pairs --region us-east-1 --query "KeyPairs[].KeyName" --output table
```
 
3. Tạo stack từ [`infrastructure/template.yaml`](infrastructure/template.yaml). Chọn `KeyName` khớp với key pair và nên đặt `SSHLocation` thành IP của bạn với hậu tố `/32`:
 
```bash
aws cloudformation deploy \
  --template-file infrastructure/template.yaml \
  --stack-name nt542-project \
  --region us-east-1 \
  --parameter-overrides KeyName=YOUR_KEY_PAIR_NAME SSHLocation=YOUR_IP/32
```
 
4. Lấy thông tin sau khi stack tạo xong:
 
```bash
aws cloudformation describe-stacks \
  --stack-name nt542-project --region us-east-1 \
  --query "Stacks[0].Outputs" --output table
```
 
   Các Output cần dùng: `LoadBalancerPublicIp`, `Worker1PrivateIp`, `Worker2PrivateIp`, `WebsiteURL`. Mở `WebsiteURL` để kiểm tra trang web qua reverse proxy (đợi khoảng hai phút để Apache cài xong).
 
5. Tạo các alias SSH. Cách nhanh là dùng script đi kèm:
 
```bash
chmod +x infrastructure/ssh_config.sh
chmod 400 ~/Downloads/your-key.pem
./infrastructure/ssh_config.sh ~/Downloads/your-key.pem
```
 
   > Script cố định region `us-east-1` và **ghi đè toàn bộ `~/.ssh/config`**. Hãy sao lưu file này trước nếu bạn đang dùng cho mục đích khác.
 
   Hoặc tự tạo các alias sau, thay phần giữ chỗ bằng giá trị thực tế:
 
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
 
   Nếu dùng hạ tầng có sẵn, cập nhật [`ansible/inventory.ini`](ansible/inventory.ini) và cấu hình SSH theo hạ tầng của bạn.
 
6. Kiểm tra Ansible kết nối được tới các máy:
 
```bash
ansible all -m ping
```
 
   Kết quả mong đợi: cả ba máy trả về `SUCCESS` và `pong`.
 
## 5. Quy trình sử dụng
 
### 5.1. Kiểm tra cấu hình
 
Lưu báo cáo ban đầu để đối chiếu sau khi khắc phục:
 
```bash
ansible-playbook playbooks/audit.yaml -e report_file=baseline.csv
```
 
Kiểm tra riêng hai mục trên nhóm máy chủ web:
 
```bash
ansible-playbook playbooks/audit.yaml -e target=webservers -e cis=2.2,4.1
```
 
### 5.2. Khắc phục các mục không đạt
 
Khi có mục `FAIL` và repo có script khắc phục tương ứng, audit in sẵn lệnh remediation. Kiểm tra danh sách máy và mục CIS trước khi chạy lệnh đó. Có thể chọn thủ công, ví dụ chỉ khắc phục mục `2.2` trên `webserver1`:
 
```bash
ansible-playbook playbooks/remediate.yaml -e target=webserver1 -e cis=2.2 -e report_file=remediation.csv
```
 
Playbook hiển thị phạm vi thay đổi và chờ nhập `yes`. Nhấn Enter để hủy. Khi mỗi máy cần xử lý các mục khác nhau, dùng biến `plan`:
 
```bash
ansible-playbook playbooks/remediate.yaml -e '{"plan":{"webserver1":["2.2"],"webserver2":["4.1"]}}'
```
 
### 5.3. Kiểm tra lại
 
```bash
ansible-playbook playbooks/audit.yaml -e report_file=after-remediation.csv
```
 
So sánh kết quả trước và sau theo cặp `Server` và `ID`. Dùng báo cáo audit sau cùng để xác nhận các mục đã chuyển sang `PASS`.
 
### 5.4. Các biến điều khiển
 
| Biến | Cách dùng |
| --- | --- |
| `target` | Tên máy, nhóm hoặc mẫu inventory. Mặc định là `all` cho audit và remediation. |
| `cis` | Một hoặc nhiều mã CIS, cách nhau bằng dấu phẩy. Mặc định là `all`, tức mọi mục có script tương ứng. |
| `plan` | Ánh xạ tên máy trong inventory tới danh sách mã CIS. Khi có `plan`, playbook lấy cả máy đích và mã CIS từ biến này. |
| `report_file` | Tên CSV lưu trong `reports/`. Đường dẫn tương đối có thư mục, ví dụ `reports/run-01/audit.csv`, được tính từ gốc repo. Khi bỏ qua, playbook đặt tên báo cáo theo thời điểm chạy. |
 
## 6. Các mục CIS đã triển khai
 
Tên, level và loại của từng mục được tra từ [`cis_catalog.json`](cis_catalog.json). Phạm vi kiểm tra thực tế được xác định bởi các script trong [`scripts/audit/`](scripts/audit/).
 
| ID | Name | Level | Type | Remediation action |
| --- | --- | :-: | --- | --- |
| 2.2 | Ensure the Log Config Module Is Enabled | 1 | Automated | Enable `LoadModule log_config_module` |
| 2.4 | Ensure the Status Module Is Disabled | 1 | Automated | Comment out `LoadModule status_module` |
| 2.5 | Ensure the Autoindex Module Is Disabled | 1 | Automated | Comment out `LoadModule autoindex_module` |
| 2.8 | Ensure the Info Module Is Disabled | 1 | Automated | Comment out `LoadModule info_module` |
| 3.2 | Ensure the Apache User Account Has an Invalid Shell | 1 | Automated | `usermod -s /sbin/nologin apache` |
| 3.3 | Ensure the Apache User Account Is Locked | 1 | Automated | `passwd -l apache` |
| 3.5 | Ensure the Group Is Set Correctly on Apache Directories and Files | 1 | Automated | `chgrp -h root` under `/etc/httpd` |
| 3.6 | Ensure Other Write Access on Apache Directories and Files Is Restricted | 1 | Manual | `chmod -R o-w` on the Apache directories |
| 3.11 | Ensure Group Write Access for the Apache Directories and Files Is Properly Restricted | 1 | Manual | `chmod g-w` on the Apache directories |
| 4.1 | Ensure Access to OS Root Directory Is Denied By Default | 1 | Automated | Set `Require all denied` in `<Directory />` |
| 5.4 | Ensure Default HTML Content Is Removed | 1 | Manual | Comment out the directives in `welcome.conf` |
| 5.8 | Ensure the HTTP TRACE Method Is Disabled | 1 | Automated | Add `TraceEnable off` |
| 5.15 | Ensure the IP Addresses for Listening for Requests Are Specified | 2 | Automated | Bind a specific IP address in the `Listen` directive |
| 5.17 | Ensure HTTP Header Referrer-Policy is set appropriately | 2 | Manual | `Header set Referrer-Policy` |
| 5.18 | Ensure HTTP Header Permissions-Policy is set appropriately | 2 | Manual | `Header always set Permissions-Policy` |
| 6.2 | Ensure a Syslog Facility Is Configured for Error Logging | 2 | Manual | `ErrorLog "syslog:local1"` |
| 6.6 | Ensure ModSecurity Is Installed and Enabled | 2 | Automated | Install `mod_security`, add `LoadModule security2_module` |
| 7.1 | Ensure mod_ssl and/or mod_nss Is Installed | 1 | Automated | Install `mod_ssl`, enable `ssl_module` |
| 9.4 | Ensure KeepAliveTimeout is Set to a Value of 15 or Less | 1 | Automated | Set `KeepAliveTimeout 15` |
| 10.4 | Ensure the LimitRequestBody Directive is Set to 102400 or Less but not 0 | 2 | Automated | Set `LimitRequestBody 102400` |
 
## 7. Cách hoạt động
 
```text
audit.yaml     ──> scripts/audit/audit_<ID>.sh         ──> CSV  ──> gợi ý lệnh remediate
remediate.yaml ──> scripts/remediate/remediate_<ID>.sh ──> CSV
```
 
- Playbook tự tìm các script theo mã CIS trong thư mục `scripts/`, chạy lần lượt từng mục trên mỗi máy rồi gom kết quả thành một file CSV trong `reports/`.
- Audit ghi `PASS` hoặc `FAIL`. Remediation có thể ghi thêm `REMEDIATED` khi script báo đã áp dụng thay đổi.
- Sau khi audit, playbook liệt kê các mục `FAIL` có script khắc phục và in sẵn lệnh `remediate.yaml` phù hợp.
- Remediation luôn hiển thị phạm vi thay đổi và yêu cầu nhập `yes` trước khi chạy.
 
CSV gồm các cột: `Server`, `ID`, `Name`, `Level`, `Type`, `Status`, `Message`, `Current`, `Expected`.
 
## 8. Kết quả thử nghiệm
 
Số liệu dưới đây được tách riêng theo từng máy và lấy từ các báo cáo trong [`results/`](https://github.com/vansonisme/nt542-project/tree/vanson/results). Mỗi lượt audit ban đầu kiểm tra **20 mục** trên mỗi máy.
 
### 8.1. Kịch bản 1: Khắc phục từ cấu hình ban đầu
 
```text
audit ban đầu → remediate → audit lại
```
 
| Máy | Bước | PASS | FAIL | REMEDIATED |
| --- | --- | :-: | :-: | :-: |
| Loadbalancer | Audit ban đầu | 7 | 13 | – |
| Loadbalancer | Khắc phục | – | – | 13 |
| Loadbalancer | Audit lại | 13 | 0 | – |
| Webserver1 | Audit ban đầu | 7 | 13 | – |
| Webserver1 | Khắc phục | – | – | 13 |
| Webserver1 | Audit lại | 13 | 0 | – |
| Webserver2 | Audit ban đầu | 7 | 13 | – |
| Webserver2 | Khắc phục | – | – | 13 |
| Webserver2 | Audit lại | 13 | 0 | – |
 
Báo cáo: [Audit ban đầu](https://github.com/vansonisme/nt542-project/blob/vanson/results/00_audit_baseline.csv) · [Khắc phục](https://github.com/vansonisme/nt542-project/blob/vanson/results/scenario_1/01_remediate.csv) · [Audit lại](https://github.com/vansonisme/nt542-project/blob/vanson/results/scenario_1/02_audit_after_remediate.csv)
 
**13 mục `FAIL` trên mỗi máy:** 2.4, 2.5, 2.8, 5.4, 5.8, 5.15, 5.17, 5.18, 6.2, 6.6, 7.1, 9.4, 10.4.
 
### 8.2. Kịch bản 2: Tạo sai lệch cấu hình rồi khắc phục
 
```text
inject_cis_faults → audit → remediate → audit lại
```
 
Playbook [`inject_cis_faults.yaml`](playbooks/inject_cis_faults.yaml) chủ động tạo 7 sai lệch trên mỗi máy. Cả 7 mục này đều `PASS` ở lượt audit ban đầu.
 
| Mục CIS | Sai lệch được tạo ra |
| --- | --- |
| 2.2 | Comment `LoadModule log_config_module` và các directive phụ thuộc |
| 3.2 | Đổi shell của `apache` thành `/bin/false` |
| 3.3 | Đặt mật khẩu ngẫu nhiên cho `apache` |
| 3.5 | Tạo file có group `apache` |
| 3.6 | Tạo file có quyền `0646` (other ghi được) |
| 3.11 | Tạo file có quyền `0664` (group ghi được) |
| 4.1 | Đổi `Require all denied` thành `Require local` |
 
| Máy | Bước | PASS | FAIL | REMEDIATED |
| --- | --- | :-: | :-: | :-: |
| Loadbalancer | Audit sau khi tạo lỗi | – | 7 | – |
| Loadbalancer | Khắc phục | – | – | 7 |
| Loadbalancer | Audit lại | 7 | 0 | – |
| Webserver1 | Audit sau khi tạo lỗi | – | 7 | – |
| Webserver1 | Khắc phục | – | – | 7 |
| Webserver1 | Audit lại | 7 | 0 | – |
| Webserver2 | Audit sau khi tạo lỗi | – | 7 | – |
| Webserver2 | Khắc phục | – | – | 7 |
| Webserver2 | Audit lại | 7 | 0 | – |
 
Báo cáo: [Audit sau tạo lỗi](https://github.com/vansonisme/nt542-project/blob/vanson/results/scenario_2/01_audit_after_inject.csv) · [Khắc phục](https://github.com/vansonisme/nt542-project/blob/vanson/results/scenario_2/02_remediate.csv) · [Audit lại](https://github.com/vansonisme/nt542-project/blob/vanson/results/scenario_2/03_audit_after_remediate.csv)
 
Mỗi máy ghi nhận đúng 7 dòng `FAIL`, khớp với 7 sai lệch ở bảng trên.
 
> **Lưu ý khi đọc kết quả:** các báo cáo "audit lại" chỉ gồm những mục đã được khắc phục (13 mục ở kịch bản 1, 7 mục ở kịch bản 2 trên mỗi máy), không phải audit lại toàn bộ 20 mục. Kết quả `PASS` cho thấy script khắc phục và script kiểm tra của dự án khớp nhau, và không thay thế việc đánh giá độc lập bằng công cụ CIS chính thức.
 
## 9. Lưu ý an toàn
 
- [`playbooks/inject_cis_faults.yaml`](playbooks/inject_cis_faults.yaml) chủ động làm sai cấu hình Apache và yêu cầu biến `target`. Chỉ chạy trên lab riêng.
- Remediation có thể khởi động lại `httpd`, sửa file cấu hình và thay đổi quyền file. Hãy audit trước và kiểm tra danh sách mục trước khi nhập `yes`.
- Mặc định `SSHLocation` là `0.0.0.0/0`, tức mở SSH cho mọi IPv4. Hãy đặt thành `IP_của_bạn/32` khi tạo stack.
- [`ansible.cfg`](ansible.cfg) tắt kiểm tra host key (`StrictHostKeyChecking=no`). Cấu hình này chỉ phù hợp cho lab.
- Không commit file khóa riêng `.pem`. Repo đã có `.gitignore` cho `*.pem`.
- NAT Gateway, Elastic IP và EC2 phát sinh chi phí khi còn tồn tại. Xóa stack sau khi thực hành.
 
## 10. Dọn dẹp tài nguyên
 
```bash
aws cloudformation delete-stack --stack-name nt542-project --region us-east-1
 
aws cloudformation wait stack-delete-complete --stack-name nt542-project --region us-east-1
```
 
Kiểm tra lại. Khi stack đã xóa, AWS trả về lỗi không tìm thấy stack:
 
```bash
aws cloudformation describe-stacks --stack-name nt542-project --region us-east-1
```
 
